import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

final macOSProfileChanges = ValueNotifier(0);

class SetupFailure implements Exception {
  const SetupFailure(this.message);
  final String message;
}

// Sensitive wizard input only travels through the child process's private pipe.
Future<Map<String, dynamic>> sendPomeInput(
  String command,
  Map<String, dynamic> input,
) async {
  final cli = locatePomeCLI();
  final process = await Process.start(
    cli.path,
    pomeArguments([command]),
    workingDirectory: cli.parent.path,
  );
  final result = (
    process.exitCode,
    process.stdout.transform(utf8.decoder).join(),
    process.stderr.transform(const Utf8Decoder(allowMalformed: true)).join(),
  ).wait;
  process.stdin.add(utf8.encode(jsonEncode(input)));
  await process.stdin.close();
  final (code, output, error) = await result;
  if (code != 0) {
    throw SetupFailure(error.trim().replaceFirst(RegExp(r'^pome: '), ''));
  }
  return output.trim().isEmpty
      ? {}
      : jsonDecode(output) as Map<String, dynamic>;
}

File _pomeCLI() {
  final directory = File(Platform.resolvedExecutable).parent.path;
  return File(
    Platform.environment['POMECODE_CLI'] ??
        '$directory${Platform.pathSeparator}pome.exe',
  ).absolute;
}

File locatePomeCLI() {
  final file = _pomeCLI();
  if (!file.existsSync()) {
    throw StateError('PomeCode CLI missing at ${file.path}');
  }
  return file;
}

File _legacyProfile() =>
    File('${_pomeCLI().parent.path}${Platform.pathSeparator}pome.json');

bool hasMacOSProfile() =>
    _userProfile().existsSync() || _legacyProfile().existsSync();

File _userProfile() {
  final directory = Platform.environment['LOCALAPPDATA'];
  if (directory == null || directory.isEmpty) return _legacyProfile();
  final separator = Platform.pathSeparator;
  return File('$directory${separator}PomeCode${separator}pome.json');
}

List<String> pomeArguments(List<String> arguments) {
  final profile = _userProfile();
  return [
    if (profile.existsSync()) ...['--config', profile.path],
    ...arguments,
  ];
}

Future<ProcessResult> runPome(List<String> arguments) {
  final cli = locatePomeCLI();
  return Process.run(
    cli.path,
    pomeArguments(arguments),
    workingDirectory: cli.parent.path,
    stdoutEncoding: const Utf8Codec(allowMalformed: true),
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );
}

Future<Map<String, dynamic>> readMacOSProfile() async {
  final user = _userProfile();
  final file = await user.exists() ? user : _legacyProfile();
  if (!await file.exists()) return {};
  return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
}

Future<void> saveMacOSProfile(Map<String, dynamic> profile) async {
  final file = _userProfile();
  await file.parent.create(recursive: true);
  final staging = await file.parent.createTemp('pome-profile-');
  final pending = File('${staging.path}${Platform.pathSeparator}pome.json');
  try {
    await pending.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert(profile)}\n',
      flush: true,
    );
    await pending.rename(file.path);
  } finally {
    if (await pending.exists()) await pending.delete();
    await staging.delete();
  }
  macOSProfileChanges.value++;
}
