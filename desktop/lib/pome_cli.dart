import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

final macOSProfileChanges = ValueNotifier(0);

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
