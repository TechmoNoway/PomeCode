import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'project_files.dart';

class GitCloneException implements Exception {
  const GitCloneException(this.message, {this.cancelled = false});

  final String message;
  final bool cancelled;

  @override
  String toString() => message;
}

class GitCloneOperation {
  GitCloneOperation._();

  late final Future<String> result;
  final _cancelled = Completer<void>();

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  void _checkCancelled() {
    if (_cancelled.isCompleted) throw _cancelledError;
  }
}

GitCloneOperation startGitClone({
  required String repository,
  required String parent,
  required String folder,
  void Function(String message)? onProgress,
}) {
  final operation = GitCloneOperation._();
  operation.result = _clone(operation, repository, parent, folder, onProgress);
  return operation;
}

Future<String> cloneGitRepository({
  required String repository,
  required String parent,
  required String folder,
  void Function(String message)? onProgress,
}) => startGitClone(
  repository: repository,
  parent: parent,
  folder: folder,
  onProgress: onProgress,
).result;

final _uriScheme = RegExp(r'^[a-z][a-z0-9+.-]*://', caseSensitive: false);
final _drivePath = RegExp(r'^[a-zA-Z]:[/\\]');
final _scpPath = RegExp(
  r'^(?:[^/@:\s]+@)?(?:\[[0-9a-fA-F:%\.]+\]|[^/\\:@\s]+):(.+)$',
);
final _control = RegExp(r'[\x00-\x1f\x7f]');
final _invalidName = RegExp(r'[<>:"/\\|?*\x00-\x1f]');
final _repoSuffix = RegExp(r'\.git$', caseSensitive: false);
final _trailingPunctuation = RegExp(r'[. ]+$');
const _cancelledError = GitCloneException(
  'Git clone canceled.',
  cancelled: true,
);
const _existsError = GitCloneException(
  'A file or folder already exists at the destination.',
);
const _destinationError = GitCloneException(
  'Could not create the cloned project in the destination folder.',
);
const _urlError = GitCloneException(
  'Use an HTTPS or SSH Git URL, or a local repository path.',
);
const _credentialsError = GitCloneException(
  'Remove credentials and parameters from the repository URL.',
);
final _activeDestinations = <String>{};

String suggestCloneFolder(String repository) {
  final input = repository.trim();
  final url = _uriScheme.hasMatch(input) ? Uri.tryParse(input) : null;
  final List<String> components;
  try {
    components =
        url?.pathSegments ??
        (_scpRepositoryPath(input) ?? input).replaceAll('\\', '/').split('/');
  } on FormatException {
    return '';
  }
  final last = components.lastWhere(
    (part) => part.isNotEmpty,
    orElse: () => '',
  );
  final suggested = last
      .replaceFirst(_repoSuffix, '')
      .replaceAll(_invalidName, '_')
      .trim()
      .replaceFirst(_trailingPunctuation, '');
  try {
    return _cloneFolder(suggested);
  } on GitCloneException {
    return '';
  }
}

String? _scpRepositoryPath(String value) =>
    _drivePath.hasMatch(value) ? null : _scpPath.firstMatch(value)?[1];

String _repositoryArgument(String repository) {
  final input = repository.trim();
  if (input.isEmpty || _control.hasMatch(input)) {
    throw const GitCloneException('Enter a Git repository URL or local path.');
  }
  if (_uriScheme.hasMatch(input)) {
    final uri = Uri.tryParse(input);
    if (uri == null || !{'https', 'ssh', 'file'}.contains(uri.scheme)) {
      throw _urlError;
    }
    if (uri.hasQuery ||
        uri.hasFragment ||
        (uri.userInfo.isNotEmpty &&
            (uri.scheme != 'ssh' ||
                uri.userInfo.contains(':') ||
                uri.userInfo.toLowerCase().contains('%3a')))) {
      throw _credentialsError;
    }
    if (uri.scheme != 'file' && uri.host.isEmpty) throw _urlError;
    return input;
  }
  final scp = _scpRepositoryPath(input);
  if (scp != null) {
    if (scp.startsWith(':')) throw _urlError;
    if (scp.contains('?') || scp.contains('#')) throw _credentialsError;
    return input;
  }
  if (input.contains('::')) throw _urlError;
  return Directory(input).absolute.path;
}

String _cloneFolder(String folder) {
  try {
    final name = normalizeProjectPath(folder.trim());
    if (!name.contains('/')) return name;
  } on ProjectEditorException {
    // The destination must be a single valid project directory name.
  }
  throw const GitCloneException('Choose a valid folder name.');
}

Future<String> _clone(
  GitCloneOperation operation,
  String repository,
  String parent,
  String folder,
  void Function(String message)? onProgress,
) async {
  final source = _repositoryArgument(repository);
  final name = _cloneFolder(folder);
  final String root;
  try {
    if (parent.trim().isEmpty || !await Directory(parent).exists()) {
      throw const GitCloneException('Choose an existing destination folder.');
    }
    root = await resolveProjectRoot(parent);
  } on FileSystemException {
    throw const GitCloneException('Choose an existing destination folder.');
  }

  operation._checkCancelled();
  final separator = Platform.pathSeparator;
  final prefix = root.endsWith(separator) ? root : '$root$separator';
  final destination = '$prefix$name';
  final key = Platform.isWindows ? destination.toLowerCase() : destination;
  if (!_activeDestinations.add(key)) throw _existsError;
  Directory? staging;
  try {
    await _requireFreeDestination(destination);
    staging = await Directory(root).createTemp('.pome-clone-');
    final checkout = Directory('${staging.path}${separator}checkout');

    operation._checkCancelled();
    onProgress?.call('Cloning repository…');
    operation._checkCancelled();
    await _runGit(operation, source, checkout.path);

    operation._checkCancelled();
    onProgress?.call('Preparing cloned project…');
    await _requireFreeDestination(destination);
    operation._checkCancelled();
    await _promoteCheckout(checkout, destination);
    return destination;
  } on FileSystemException {
    await _requireFreeDestination(destination);
    throw _destinationError;
  } finally {
    try {
      if (staging != null) await staging.delete(recursive: true);
    } on FileSystemException {
      // Cleanup must not obscure the clone result.
    } finally {
      _activeDestinations.remove(key);
    }
  }
}

Future<void> _promoteCheckout(Directory checkout, String destination) async {
  if (!Platform.isWindows) {
    await checkout.rename(destination);
    return;
  }
  final source = checkout.path;
  await Isolate.run(() => _moveDirectoryWithoutReplacing(source, destination));
}

final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _localAlloc = _kernel32
    .lookupFunction<
      Pointer<Uint16> Function(Uint32, UintPtr),
      Pointer<Uint16> Function(int, int)
    >('LocalAlloc');
final _localFree = _kernel32
    .lookupFunction<
      Pointer<Uint16> Function(Pointer<Uint16>),
      Pointer<Uint16> Function(Pointer<Uint16>)
    >('LocalFree');
final _moveFile = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<Uint16>, Pointer<Uint16>),
      int Function(Pointer<Uint16>, Pointer<Uint16>)
    >('MoveFileW');

void _moveDirectoryWithoutReplacing(String source, String destination) {
  // MoveFileW fails if an entity already exists at the destination, including
  // when another process creates it after the Dart existence check.
  final from = _windowsPathBuffer(source);
  try {
    final to = _windowsPathBuffer(destination);
    try {
      if (_moveFile(from, to) == 0) {
        throw const FileSystemException('Could not move the staged checkout.');
      }
    } finally {
      _localFree(to);
    }
  } finally {
    _localFree(from);
  }
}

Pointer<Uint16> _windowsPathBuffer(String path) {
  final windowsPath = path.replaceAll('/', '\\');
  final extendedPath = windowsPath.startsWith(r'\\?\')
      ? windowsPath
      : windowsPath.startsWith(r'\\')
      ? r'\\?\UNC\' + windowsPath.substring(2)
      : r'\\?\' + windowsPath;
  final units = extendedPath.codeUnits;
  final pointer = _localAlloc(0, (units.length + 1) * sizeOf<Uint16>());
  if (pointer == nullptr) {
    throw const FileSystemException('Could not prepare the checkout path.');
  }
  final buffer = pointer.asTypedList(units.length + 1);
  buffer.setRange(0, units.length, units);
  buffer[units.length] = 0;
  return pointer;
}

Future<void> _requireFreeDestination(String destination) async {
  if (await FileSystemEntity.type(destination, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw _existsError;
  }
}

Future<void> _runGit(
  GitCloneOperation operation,
  String source,
  String checkout,
) async {
  final Process process;
  try {
    process = await Process.start(
      Platform.isWindows ? 'git.exe' : 'git',
      ['clone', '--progress', '--', source, checkout],
      runInShell: false,
      environment: {
        'GIT_TERMINAL_PROMPT': '0',
        'GIT_ALLOW_PROTOCOL': 'https:ssh:file',
      },
    );
  } on ProcessException {
    throw const GitCloneException(
      'Install Git for Windows and make it available on PATH.',
    );
  }

  const outputLimit = 4096;
  var tail = '';
  final stdout = process.stdout.listen((_) {});
  final stderr = process.stderr
      .transform(const Utf8Decoder(allowMalformed: true))
      .listen((chunk) {
        final contents = tail + chunk;
        final start = contents.length > outputLimit
            ? contents.length - outputLimit
            : 0;
        tail = contents.substring(start);
      });
  final output = Future.wait([stdout.asFuture<void>(), stderr.asFuture<void>()])
      .then<void>((_) {}, onError: (Object _, StackTrace _) {});
  unawaited(
    process.stdin.close().then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    ),
  );
  try {
    final exitCode = await Future.any<int?>([
      process.exitCode,
      operation._cancelled.future.then((_) => null),
    ]).timeout(const Duration(minutes: 20));
    if (exitCode == null) {
      await _terminateGit(process);
      throw _cancelledError;
    }
    await output.timeout(const Duration(seconds: 3), onTimeout: () {});
    operation._checkCancelled();
    if (exitCode != 0) throw _gitError(tail);
  } on TimeoutException {
    await _terminateGit(process);
    throw const GitCloneException('Git clone timed out.');
  } finally {
    await stdout.cancel();
    await stderr.cancel();
  }
}

Future<void> _terminateGit(Process process) async {
  final systemRoot = Platform.environment['SystemRoot'];
  if (Platform.isWindows && systemRoot != null) {
    try {
      await Process.run('$systemRoot\\System32\\taskkill.exe', [
        '/PID',
        '${process.pid}',
        '/T',
        '/F',
      ]).timeout(const Duration(seconds: 5));
    } on ProcessException {
      // process.kill is also attempted below.
    } on TimeoutException {
      // process.kill is also attempted below.
    }
  }
  process.kill();
  await process.exitCode.timeout(
    const Duration(seconds: 5),
    onTimeout: () => -1,
  );
}

GitCloneException _gitError(String output) {
  final lower = output.toLowerCase();
  if (lower.contains('authentication failed') ||
      lower.contains('permission denied') ||
      lower.contains('could not read username') ||
      lower.contains('host key verification failed')) {
    return const GitCloneException(
      'Git authentication failed. Check your Git credentials or SSH key.',
    );
  }
  return const GitCloneException(
    'Git could not clone this repository. Check its address and your Git credentials.',
  );
}
