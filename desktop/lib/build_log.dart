import 'dart:convert';

import 'package:flutter/foundation.dart';

enum BuildLogSource {
  cocoaPods('cocoapods', 'CocoaPods'),
  xcodeApp('xcode-app', 'Xcode App'),
  xcodePods('xcode-pods', 'Xcode Pods'),
  xcode('xcode', 'Xcode'),
  flutter('flutter', 'Flutter'),
  system('system', 'PomeCode');

  const BuildLogSource(this.wireName, this.label);

  final String wireName;
  final String label;
}

enum BuildLogSeverity {
  info('Info'),
  warning('Warnings'),
  error('Errors'),
  note('Notes');

  const BuildLogSeverity(this.label);

  final String label;
}

class BuildLogEntry {
  const BuildLogEntry(
    this.message, {
    this.source = BuildLogSource.system,
    this.severity = BuildLogSeverity.info,
    this.target,
    this.file,
    this.relativeFile,
    this.line,
    this.column,
  });

  final String message;
  final BuildLogSource source;
  final BuildLogSeverity severity;
  final String? target;
  final String? file;
  final String? relativeFile;
  final int? line;
  final int? column;

  String? get location {
    final path = file;
    if (path == null) return null;
    return [path, line, column].nonNulls.join(':');
  }
}

({String? progress, BuildLogEntry? entry}) parsePomeOutput(String line) {
  if (line.startsWith('@pome ')) {
    try {
      final event = jsonDecode(line.substring(6));
      if (event is Map<String, dynamic> && event['message'] is String) {
        final message = event['message'] as String;
        if (event['type'] == 'log') {
          final source = BuildLogSource.values
              .where((source) => source.wireName == event['source'])
              .firstOrNull;
          final severity = BuildLogSeverity.values
              .where((severity) => severity.name == event['severity'])
              .firstOrNull;
          return (
            progress: null,
            entry: BuildLogEntry(
              message,
              source: source ?? BuildLogSource.system,
              severity: severity ?? BuildLogSeverity.info,
              target: _eventField<String>(event, 'target'),
              file: _eventField<String>(event, 'file'),
              relativeFile: _eventField<String>(event, 'relativeFile'),
              line: _eventField<int>(event, 'line'),
              column: _eventField<int>(event, 'column'),
            ),
          );
        }
        if (event['type'] == null || event['type'] == 'progress') {
          return (progress: message, entry: null);
        }
      }
    } on FormatException {
      // Malformed machine output remains available as a plain log line.
    }
  }
  return (
    progress: null,
    entry: BuildLogEntry(
      line,
      severity: line.startsWith('pome:')
          ? BuildLogSeverity.error
          : BuildLogSeverity.info,
    ),
  );
}

T? _eventField<T>(Map<String, dynamic> event, String key) {
  final value = event[key];
  return value is T ? value : null;
}

class BuildLog extends ChangeNotifier {
  final _entries = <BuildLogEntry>[];
  final _issues = <BuildLogEntry>[];
  int _session = 0;
  int _errorCount = 0;
  BuildLogEntry? _firstError;
  BuildLogEntry? _firstSourceError;
  final _errorLines = <String, Set<int>>{};

  int get session => _session;
  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;
  int get errorCount =>
      _errorCount == 0 && _firstError != null ? 1 : _errorCount;
  int get issueCount => _issues.length + (errorCount - _errorCount);

  Iterable<BuildLogEntry> get issues sync* {
    yield* _issues;
    if (_errorCount == 0 && _firstError != null) yield _firstError!;
  }

  BuildLogEntry? get primaryError => _firstSourceError ?? _firstError;
  Set<int> errorLinesFor(String path) =>
      Set.unmodifiable(_errorLines[path] ?? const <int>{});

  BuildLogEntry operator [](int index) => _entries[index];

  String get text => _entries.map((entry) => entry.message).join('\n');

  void start() {
    _session++;
    _entries.clear();
    _issues.clear();
    _errorCount = 0;
    _firstError = null;
    _firstSourceError = null;
    _errorLines.clear();
    notifyListeners();
  }

  void append(BuildLogEntry entry) {
    _entries.add(entry);
    if (entry.severity == BuildLogSeverity.error) {
      _firstError ??= entry;
      if (entry.message.trim() != '** BUILD FAILED **' &&
          !(entry.source == BuildLogSource.system &&
              entry.message.startsWith('pome:'))) {
        _errorCount++;
        _issues.add(entry);
      }
      final source = entry.relativeFile;
      final line = entry.line;
      if (source != null && source.isNotEmpty && line != null && line > 0) {
        _firstSourceError ??= entry;
        _errorLines.putIfAbsent(source, () => {}).add(line);
      }
    } else if (entry.severity == BuildLogSeverity.warning) {
      _issues.add(entry);
    }
    notifyListeners();
  }
}
