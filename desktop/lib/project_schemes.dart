import 'dart:convert';
import 'dart:io';

import 'package:xml/xml.dart';

import 'project_files.dart';

const _projectExtension = '.xcodeproj';
const _workspaceExtension = '.xcworkspace';
const _schemeExtension = '.xcscheme';
const _metadataLimit = 1024 * 1024;

Future<List<String>> readSharedSchemes(
  String root, {
  String? xcodeTarget,
  required bool flutter,
}) async {
  try {
    final canonicalRoot = await resolveProjectRoot(root);
    final containers = flutter
        ? await _flutterContainers(canonicalRoot)
        : await _nativeContainers(canonicalRoot, xcodeTarget);
    final names = <String>{};
    for (final container in containers) {
      final folder = '$container/xcshareddata/xcschemes';
      for (final file in await _children(canonicalRoot, folder)) {
        if (file is! File) continue;
        final fileName = _basename(file.path);
        if (!fileName.endsWith(_schemeExtension) ||
            fileName.length == _schemeExtension.length) {
          continue;
        }
        final name = fileName.substring(
          0,
          fileName.length - _schemeExtension.length,
        );
        if (!flutter ||
            await _isFlutterFlavor(canonicalRoot, '$folder/$fileName', name)) {
          names.add(name);
        }
      }
    }
    return names.toList()..sort();
  } on FileSystemException {
    return [];
  } on ProjectEditorException {
    return [];
  }
}

Future<List<String>> _nativeContainers(String root, String? xcodeTarget) async {
  if (xcodeTarget == null || xcodeTarget.trim().isEmpty) return [];
  final target = normalizeProjectPath(xcodeTarget.trim());
  if (target.endsWith(_projectExtension)) return [target];
  if (!target.endsWith(_workspaceExtension)) return [];
  if (await _directory(root, target) != null) {
    return [target, ...await _workspaceProjects(root, target)];
  }

  // A CocoaPods workspace may only be created when the guest builds the app.
  final parent = await _directory(root, _parent(target));
  if (parent == null) return [];
  final path =
      '${parent.path}${Platform.pathSeparator}${target.split('/').last}';
  if (await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    return [];
  }
  return [
    '${target.substring(0, target.length - _workspaceExtension.length)}$_projectExtension',
  ];
}

Future<List<String>> _flutterContainers(String root) async {
  final directories = (await _children(root, 'ios'))
      .whereType<Directory>()
      .map((entry) => _basename(entry.path))
      .where((name) => !name.startsWith('.'))
      .toList();
  String? choose(String extension) {
    final matching = directories.where((name) => name.endsWith(extension));
    final runner = 'Runner$extension';
    if (matching.contains(runner)) return 'ios/$runner';
    return matching.length == 1 ? 'ios/${matching.single}' : null;
  }

  final project = choose(_projectExtension);
  final workspace = choose(_workspaceExtension);
  if (workspace == null) return [?project];
  final projects = await _workspaceProjects(root, workspace);
  return [
    workspace,
    ...(projects.isNotEmpty ? projects : [?project]),
  ];
}

Future<Set<String>> _workspaceProjects(String root, String workspace) async {
  final xml = await _readXml(root, '$workspace/contents.xcworkspacedata');
  if (xml == null || xml.name.local != 'Workspace') return {};
  final workspaceParent = _parent(workspace);
  final projects = <String>{};
  final pending = <({XmlElement element, String? groupPath})>[
    for (final element in xml.childElements)
      (element: element, groupPath: workspaceParent),
  ];
  while (pending.isNotEmpty) {
    final (element: element, groupPath: groupPath) = pending.removeLast();
    final location = element.getAttribute('location');
    final path = _referencePath(
      location,
      workspaceParent: workspaceParent,
      groupPath: groupPath,
    );
    if (element.name.local == 'Group') {
      pending.addAll([
        for (final child in element.childElements)
          (element: child, groupPath: path),
      ]);
    } else if (element.name.local == 'FileRef' &&
        location != null &&
        path != null &&
        path.endsWith(_projectExtension)) {
      projects.add(path);
    }
  }
  return projects;
}

String? _referencePath(
  String? location, {
  required String workspaceParent,
  required String? groupPath,
}) {
  if (location == null) return groupPath;
  final separator = location.indexOf(':');
  if (separator < 0) return null;
  final base = switch (location.substring(0, separator)) {
    'group' => groupPath,
    'container' || 'self' => workspaceParent,
    _ => null,
  };
  final relative = location.substring(separator + 1).replaceAll('\\', '/');
  if (base == null || relative.startsWith('/') || relative.contains(':')) {
    return null;
  }
  final path = base.isEmpty ? <String>[] : base.split('/');
  for (final part in relative.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (path.isEmpty) return null;
      path.removeLast();
    } else {
      path.add(part);
    }
  }
  try {
    return path.isEmpty ? '' : normalizeProjectPath(path.join('/'));
  } on ProjectEditorException {
    return null;
  }
}

Future<bool> _isFlutterFlavor(String root, String relative, String name) async {
  if (name.toLowerCase() == 'runner') return false;
  final scheme = await _readXml(root, relative);
  if (scheme == null || scheme.name.local != 'Scheme') return false;
  for (final launch in scheme.findElements('LaunchAction')) {
    final config = launch.getAttribute('buildConfiguration')?.toLowerCase();
    if (config != 'debug-${name.toLowerCase()}') continue;
    for (final runnable in launch.findElements('BuildableProductRunnable')) {
      if (runnable.findElements('BuildableReference').any((entry) {
        return entry
                .getAttribute('BuildableName')
                ?.toLowerCase()
                .endsWith('.app') ==
            true;
      })) {
        return true;
      }
    }
  }
  return false;
}

Future<XmlElement?> _readXml(String root, String relative) async {
  try {
    final path = await resolveProjectPath(root, relative, directory: false);
    final file = File(path);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size > _metadataLimit) {
      return null;
    }
    final input = await file.open();
    try {
      final bytes = await input.read(_metadataLimit + 1);
      if (bytes.length > _metadataLimit) return null;
      return XmlDocument.parse(utf8.decode(bytes)).childElements.firstOrNull;
    } finally {
      await input.close();
    }
  } on XmlException {
    return null;
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  } on ProjectEditorException {
    return null;
  }
}

Future<Directory?> _directory(String root, String relative) async {
  if (relative.isEmpty) return Directory(root);
  try {
    final path = await resolveProjectPath(root, relative, directory: true);
    final directory = Directory(path);
    return await directory.exists() ? directory : null;
  } on FileSystemException {
    return null;
  } on ProjectEditorException {
    return null;
  }
}

Future<List<FileSystemEntity>> _children(String root, String relative) async {
  final directory = await _directory(root, relative);
  if (directory == null) return [];
  try {
    return await directory.list(followLinks: false).toList();
  } on FileSystemException {
    return [];
  }
}

String _basename(String path) => path.split(Platform.pathSeparator).last;

String _parent(String relative) {
  final separator = relative.lastIndexOf('/');
  return separator < 0 ? '' : relative.substring(0, separator);
}
