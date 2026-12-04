import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

import 'project_files.dart';

enum DependencyManager { cocoaPods, swiftPackageManager, flutterPub }

class ProjectDependency {
  const ProjectDependency({required this.name, required this.version});

  final String name;
  final String version;
}

enum LockfileStatus { ready, missing, unreadable }

class DependencyLockfile {
  const DependencyLockfile({
    required this.manager,
    required this.status,
    this.path,
    this.dependencies = const [],
  });

  final DependencyManager manager;
  final String? path;
  final LockfileStatus status;
  final List<ProjectDependency> dependencies;
}

const _maxLockfileBytes = 2 * 1024 * 1024;
const _sharedSwiftLock = 'xcshareddata/swiftpm/Package.resolved';
const _generatedDirectories = {
  '.build',
  '.dart_tool',
  '.git',
  '.pub-cache',
  '.symlinks',
  'build',
  'deriveddata',
  'ephemeral',
  'node_modules',
  'pods',
};

Future<List<DependencyLockfile>> readProjectDependencies(
  String root, {
  String? xcodeTarget,
  bool flutter = false,
}) async {
  final String canonicalRoot;
  try {
    canonicalRoot = await resolveProjectRoot(root);
  } on FileSystemException {
    return [
      for (final manager in DependencyManager.values)
        DependencyLockfile(manager: manager, status: LockfileStatus.unreadable),
    ];
  }

  final target = flutter
      ? 'ios/Runner.xcworkspace'
      : _projectXcodeTarget(xcodeTarget);
  final parent = target == null ? '' : _parentDirectory(target);
  final results = await Future.wait([
    _readLockfiles(canonicalRoot, DependencyManager.cocoaPods, [
      if (parent.isNotEmpty) '$parent/Podfile.lock',
      'Podfile.lock',
      if (target == null) 'ios/Podfile.lock',
    ], selectFirst: target != null),
    _readSwiftLockfiles(canonicalRoot, target, flutter: flutter),
    _readLockfiles(canonicalRoot, DependencyManager.flutterPub, [
      'pubspec.lock',
    ]),
  ]);
  return [for (final lockfiles in results) ...lockfiles];
}

String? _projectXcodeTarget(String? target) {
  if (target == null || target.trim().isEmpty) return null;
  try {
    final normalized = normalizeProjectPath(target.trim());
    if (_isXcodeContainer(normalized) &&
        !normalized.split('/').any(_isGeneratedDirectory)) {
      return normalized;
    }
  } on ProjectEditorException {
    // A target outside this project cannot determine its lockfile scope.
  }
  return null;
}

bool _isXcodeContainer(String path) =>
    path.endsWith('.xcworkspace') || path.endsWith('.xcodeproj');

bool _isGeneratedDirectory(String part) =>
    _generatedDirectories.contains(part.toLowerCase());

String _parentDirectory(String file) {
  final separator = file.lastIndexOf('/');
  return separator < 0 ? '' : file.substring(0, separator);
}

String _swiftLockPath(String container) => container.endsWith('.xcworkspace')
    ? '$container/$_sharedSwiftLock'
    : '$container/project.xcworkspace/$_sharedSwiftLock';

Future<List<DependencyLockfile>> _readSwiftLockfiles(
  String root,
  String? target, {
  required bool flutter,
}) async {
  const manager = DependencyManager.swiftPackageManager;
  if (target == null) {
    return _readLockfiles(
      root,
      manager,
      await _discoverSwiftLocks(root, ['', 'ios']),
      selectFirst: false,
    );
  }

  final isWorkspace = target.endsWith('.xcworkspace');
  final sibling =
      target.substring(0, target.lastIndexOf('.')) +
      (isWorkspace ? '.xcodeproj' : '.xcworkspace');
  final parent = _parentDirectory(target);
  final selected = await _readLockfiles(root, manager, [
    _swiftLockPath(target),
    _swiftLockPath(sibling),
    if (!flutter && parent.isNotEmpty) '$parent/Package.resolved',
    if (!flutter) 'Package.resolved',
  ]);
  if (!flutter || selected.single.status != LockfileStatus.missing) {
    return selected;
  }

  final ios = await _readLockfiles(
    root,
    manager,
    await _discoverSwiftLocks(root, ['ios']),
    selectFirst: false,
  );
  if (ios.first.status != LockfileStatus.missing) return ios;
  return _readLockfiles(root, manager, ['Package.resolved']);
}

Future<List<String>> _discoverSwiftLocks(
  String root,
  List<String> scopes,
) async {
  final containers = <String>[];
  for (final scope in scopes) {
    try {
      final path = scope.isEmpty
          ? root
          : await resolveProjectPath(root, scope, directory: true);
      await for (final entry in Directory(path).list(followLinks: false)) {
        if (entry is! Directory) continue;
        final name = entry.path.split(Platform.pathSeparator).last;
        if (_isXcodeContainer(name)) {
          containers.add(scope.isEmpty ? name : '$scope/$name');
        }
      }
    } on FileSystemException {
      // This scope does not supply any discoverable Xcode containers.
    } on ProjectEditorException {
      // Never inspect containers through a directory outside the project.
    }
  }
  containers.sort();
  return [
    for (final scope in scopes)
      scope.isEmpty ? 'Package.resolved' : '$scope/Package.resolved',
    for (final container in containers) _swiftLockPath(container),
  ];
}

Future<List<DependencyLockfile>> _readLockfiles(
  String root,
  DependencyManager manager,
  List<String> candidates, {
  bool selectFirst = true,
}) async {
  final locks = <DependencyLockfile>[];
  for (final candidate in candidates) {
    final lock = await _readLockfile(root, manager, candidate);
    if (lock == null) continue;
    locks.add(lock);
    if (selectFirst) break;
  }
  return locks.isEmpty
      ? [DependencyLockfile(manager: manager, status: LockfileStatus.missing)]
      : locks;
}

Future<DependencyLockfile?> _readLockfile(
  String root,
  DependencyManager manager,
  String relative,
) async {
  try {
    final separator = Platform.pathSeparator;
    final prefix = root.endsWith(separator) ? root : '$root$separator';
    final candidate = '$prefix${relative.replaceAll('/', separator)}';
    if (await FileSystemEntity.type(candidate, followLinks: false) ==
        FileSystemEntityType.notFound) {
      return null;
    }

    final path = await resolveProjectPath(root, relative, directory: false);
    final file = File(path);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size > _maxLockfileBytes) {
      throw const FormatException('Lockfile is invalid or too large.');
    }
    final handle = await file.open();
    final List<int> bytes;
    try {
      bytes = await handle.read(_maxLockfileBytes + 1);
    } finally {
      await handle.close();
    }
    if (bytes.length > _maxLockfileBytes) {
      throw const FormatException('Lockfile is too large.');
    }

    final text = utf8.decode(bytes);
    final dependencies = switch (manager) {
      DependencyManager.cocoaPods => _parsePods(text),
      DependencyManager.swiftPackageManager => _parseSwiftPackages(text),
      DependencyManager.flutterPub => _parsePub(text),
    };
    dependencies.sort((a, b) => a.name.compareTo(b.name));
    return DependencyLockfile(
      manager: manager,
      path: relative,
      status: LockfileStatus.ready,
      dependencies: List.unmodifiable(dependencies),
    );
  } on Object catch (error) {
    if (error is! FileSystemException &&
        error is! ProjectEditorException &&
        error is! FormatException &&
        error is! YamlException) {
      rethrow;
    }
    return DependencyLockfile(
      manager: manager,
      path: relative,
      status: LockfileStatus.unreadable,
    );
  }
}

final _podVersion = RegExp(r'^(.+) \(([^()]+)\)$');

List<ProjectDependency> _parsePods(String text) {
  final document = loadYaml(text);
  if (document is! Map) throw const FormatException('Invalid Podfile.lock.');
  if (!document.containsKey('PODS') && document['COCOAPODS'] is String) {
    return [];
  }
  final pods = document['PODS'];
  if (pods is! List) throw const FormatException('Missing installed Pods.');
  final dependencies = <ProjectDependency>[];
  for (final pod in pods) {
    for (final nameAndVersion in pod is Map ? pod.keys : [pod]) {
      final match = _podVersion.firstMatch(_lockString(nameAndVersion));
      if (match == null) throw const FormatException('Invalid Pod version.');
      dependencies.add(ProjectDependency(name: match[1]!, version: match[2]!));
    }
  }
  return dependencies;
}

List<ProjectDependency> _parsePub(String text) {
  final document = loadYaml(text);
  final packages = document is Map ? document['packages'] : null;
  if (packages is! Map) throw const FormatException('Missing Pub packages.');
  return [
    for (final entry in packages.entries)
      ProjectDependency(
        name: _lockString(entry.key),
        version: _lockString(
          entry.value is Map ? entry.value['version'] : null,
        ),
      ),
  ];
}

List<ProjectDependency> _parseSwiftPackages(String text) {
  final document = jsonDecode(text);
  if (document is! Map) {
    throw const FormatException('Invalid Package.resolved.');
  }
  final version = document['version'];
  final object = document['object'];
  final Object? pins = switch (version) {
    1 when object is Map => object['pins'],
    2 || 3 => document['pins'],
    _ => null,
  };
  if (pins is! List) throw const FormatException('Missing Swift package pins.');

  return pins.map((pin) {
    final state = pin is Map ? pin['state'] : null;
    if (pin is! Map || state is! Map) {
      throw const FormatException('Invalid Swift package pin.');
    }
    return ProjectDependency(
      name: _lockString(pin[version == 1 ? 'package' : 'identity']),
      version: _swiftPinVersion(state),
    );
  }).toList();
}

String _swiftPinVersion(Map state) {
  if (state['version'] != null) return _lockString(state['version']);
  final revision = _lockString(state['revision']);
  final branch = state['branch'];
  return branch == null ? revision : '${_lockString(branch)} @ $revision';
}

String _lockString(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Missing lockfile value.');
  }
  return value;
}
