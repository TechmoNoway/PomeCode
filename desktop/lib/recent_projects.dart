import 'dart:convert';
import 'dart:io';

class RecentProject {
  const RecentProject({required this.path, required this.flutter});

  final String path;
  final bool flutter;

  String get name {
    final parts = path.split(_separators).where((part) => part.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }
}

class RecentProjectsStore {
  RecentProjectsStore([File? file]) : _file = file?.absolute;

  factory RecentProjectsStore.local() {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.trim().isEmpty) return RecentProjectsStore();
    final separator = Platform.pathSeparator;
    return RecentProjectsStore(
      File('$local${separator}PomeCode${separator}recent-projects.json'),
    );
  }

  static const _limit = 10;
  static final _fileOperations = <String, Future<void>>{};

  final File? _file;
  List<RecentProject> _memory = const [];
  Future<void>? _memoryOperation;

  Future<List<RecentProject>> load() => _serialize(_read);

  Future<List<RecentProject>> remember(RecentProject entry) =>
      _serialize(() async {
        if (entry.path.trim().isEmpty) {
          throw ArgumentError.value(
            entry.path,
            'path',
            'Expected a project path.',
          );
        }
        final previous = await _read();
        final key = _pathKey(entry.path);
        return _save([
          entry,
          for (final project in previous)
            if (_pathKey(project.path) != key) project,
        ]);
      });

  Future<List<RecentProject>> remove(String path) => _serialize(() async {
    final previous = await _read();
    final key = _pathKey(path);
    final remaining = previous
        .where((entry) => _pathKey(entry.path) != key)
        .toList();
    return remaining.length == previous.length ? previous : _save(remaining);
  });

  Future<List<RecentProject>> _serialize(
    Future<List<RecentProject>> Function() operation,
  ) {
    final file = _file;
    final key = file == null ? null : _pathKey(file.path);
    final previous = key == null ? _memoryOperation : _fileOperations[key];
    final result = previous == null
        ? Future<List<RecentProject>>.sync(operation)
        : previous.then((_) => operation());

    late final Future<void> settled;
    void clear() {
      if (key == null) {
        if (identical(_memoryOperation, settled)) _memoryOperation = null;
      } else if (identical(_fileOperations[key], settled)) {
        _fileOperations.remove(key);
      }
    }

    settled = result.then<void>(
      (_) => clear(),
      onError: (Object _, StackTrace _) => clear(),
    );
    if (key == null) {
      _memoryOperation = settled;
    } else {
      _fileOperations[key] = settled;
    }
    return result;
  }

  Future<List<RecentProject>> _read() async {
    final file = _file;
    if (file == null) return _memory;
    if (!await file.exists()) return const [];

    final Object? data;
    try {
      data = jsonDecode(utf8.decode(await file.readAsBytes()));
    } on FormatException {
      return const [];
    }
    if (data is! List) return const [];

    final entries = <RecentProject>[];
    final seen = <String>{};
    for (final row in data) {
      if (row case {'path': final String path, 'flutter': final bool flutter}) {
        if (path.trim().isNotEmpty && seen.add(_pathKey(path))) {
          entries.add(RecentProject(path: path, flutter: flutter));
          if (entries.length == _limit) break;
        }
      }
    }
    return List.unmodifiable(entries);
  }

  Future<List<RecentProject>> _save(List<RecentProject> entries) async {
    final history = List<RecentProject>.unmodifiable(entries.take(_limit));
    final file = _file;
    if (file == null) {
      _memory = history;
      return history;
    }

    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('.recent-projects-');
    try {
      final pending = File(
        '${staging.path}${Platform.pathSeparator}history.json',
      );
      await pending.writeAsString(
        jsonEncode([
          for (final entry in history)
            {'path': entry.path, 'flutter': entry.flutter},
        ]),
        flush: true,
      );
      await pending.rename(file.path);
    } finally {
      try {
        await staging.delete(recursive: true);
      } on FileSystemException {
        // Preserve the result of the save if temporary file cleanup fails.
      }
    }
    return history;
  }
}

final _separators = RegExp(r'[/\\]+');
final _windowsPath = RegExp(r'^(?:[a-zA-Z]:/|//)');
final _trailingSlashes = RegExp(r'/+$');

String _pathKey(String path) {
  final slashes = path.replaceAll('\\', '/');
  if (Platform.isWindows || _windowsPath.hasMatch(slashes)) {
    return slashes.replaceFirst(_trailingSlashes, '').toLowerCase();
  }
  return path;
}
