import 'dart:io';

class ProjectEditorException implements Exception {
  const ProjectEditorException(this.message, {this.path});

  final String message;
  final String? path;

  @override
  String toString() => path == null ? message : '$message ($path)';
}

final _invalidPathCharacter = RegExp(r'[<>:"|?*\x00-\x1f]');
final _windowsDeviceName = RegExp(
  r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³])(\.|$)',
  caseSensitive: false,
);

String normalizeProjectPath(String relative) {
  final normalized = relative.replaceAll('\\', '/');
  if (normalized.split('/').any((part) {
    return part.isEmpty ||
        part == '.' ||
        part == '..' ||
        _invalidPathCharacter.hasMatch(part) ||
        (Platform.isWindows &&
            (part.endsWith('.') ||
                part.endsWith(' ') ||
                _windowsDeviceName.hasMatch(part)));
  })) {
    throw const ProjectEditorException('Choose a file inside the project.');
  }
  return normalized;
}

Future<String> resolveProjectRoot(String root) =>
    Directory(root).absolute.resolveSymbolicLinks();

Future<String> resolveProjectPath(
  String canonicalRoot,
  String relative, {
  required bool directory,
}) async {
  final separator = Platform.pathSeparator;
  final prefix = canonicalRoot.endsWith(separator)
      ? canonicalRoot
      : '$canonicalRoot$separator';
  final path =
      '$prefix${normalizeProjectPath(relative).replaceAll('/', separator)}';
  final entity = directory ? Directory(path) : File(path);
  final resolved = await entity.resolveSymbolicLinks();
  if (!resolved.startsWith(prefix)) {
    throw const ProjectEditorException('Choose a file inside the project.');
  }
  return resolved;
}

bool skipProjectDirectory(String name, String path) {
  return const {
        '.dart_tool',
        '.git',
        '.symlinks',
        'deriveddata',
        'node_modules',
        'pods',
        'xcuserdata',
      }.contains(name.toLowerCase()) ||
      path.toLowerCase() == 'build' ||
      name.startsWith('.pome-save-');
}
