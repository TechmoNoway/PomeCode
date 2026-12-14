import 'dart:convert';
import 'dart:io';

enum SetupStep { welcome, requirements, nextSteps }

enum SetupPath { create, existing }

enum SetupStatus { active, skipped, finished }

class SetupProgress {
  const SetupProgress({
    this.step = SetupStep.welcome,
    this.path,
    this.createdVM,
    this.status = SetupStatus.active,
  });

  final SetupStep step;
  final SetupPath? path;
  final String? createdVM;
  final SetupStatus status;

  SetupProgress move(SetupStep destination, {SetupPath? choice}) =>
      SetupProgress(
        step: destination,
        path: choice ?? path,
        createdVM: createdVM,
      );

  SetupProgress dismiss(SetupStatus reason) => SetupProgress(
    step: step,
    path: path,
    status: reason,
    createdVM: createdVM,
  );

  Map<String, Object?> toJson() => {
    'version': 1,
    'step': step.name,
    'path': path?.name,
    'status': status.name,
    if (createdVM != null) 'createdVM': createdVM,
  };

  static SetupProgress parse(Object? json) {
    if (json is! Map || json['version'] != 1) return const SetupProgress();
    final step = SetupStep.values.asNameMap()[json['step']];
    final path = SetupPath.values.asNameMap()[json['path']];
    final status = SetupStatus.values.asNameMap()[json['status']];
    if (step == null ||
        status == null ||
        (step != SetupStep.welcome && path == null)) {
      return const SetupProgress();
    }
    final vm = json['createdVM'];
    return SetupProgress(
      step: step,
      path: path,
      status: status,
      createdVM:
          vm is String &&
              RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$').hasMatch(vm)
          ? vm
          : null,
    );
  }
}

class SetupStore {
  SetupStore({this.file, this.progress = const SetupProgress()});

  final File? file;
  SetupProgress progress;

  static Future<SetupStore> load(File? file, {bool configured = false}) async {
    try {
      if (file != null && await file.exists()) {
        return SetupStore(
          file: file,
          progress: SetupProgress.parse(jsonDecode(await file.readAsString())),
        );
      }
    } on FormatException {
      // Restart an unreadable checkpoint without touching connection settings.
    } on FileSystemException {
      // A write failure is reported in the wizard, never block the editor.
    }
    return SetupStore(
      file: file,
      progress: SetupProgress(
        status: configured ? SetupStatus.finished : SetupStatus.active,
      ),
    );
  }

  Future<void> save(SetupProgress next) async {
    progress = next;
    final target = file;
    if (target == null) return;
    await target.parent.create(recursive: true);
    final pending = File('${target.path}.$pid.tmp');
    try {
      await pending.writeAsString(jsonEncode(next), flush: true);
      await pending.rename(target.path);
    } finally {
      if (await pending.exists()) await pending.delete();
    }
  }
}
