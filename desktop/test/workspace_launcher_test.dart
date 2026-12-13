import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/build_console.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/main.dart';
import 'package:pomecode_desktop/project_editor.dart';
import 'package:pomecode_desktop/project_launcher.dart';
import 'package:pomecode_desktop/recent_projects.dart';

import 'launcher_test_support.dart';

void main() {
  testWidgets('starts at the launcher and reopens a recent project', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1120, 780);
    addTearDown(tester.view.reset);
    final fixture = Directory.systemTemp.createTempSync('pome-launcher-');
    addTearDown(() => fixture.deleteSync(recursive: true));
    final separator = Platform.pathSeparator;
    final project = Directory('${fixture.path}${separator}test-project')
      ..createSync();
    final pubspec = File('${project.path}${separator}pubspec.yaml')
      ..writeAsStringSync('name: test_project\n');
    final windowModes = <bool>[];
    final picks = _mockProjectPicker(
      tester,
      project.path,
      windowModes: windowModes,
    );

    await tester.pumpWidget(
      PomeCode(
        initialAppearance: ThemeMode.dark,
        recentProjects: RecentProjectsStore(),
      ),
    );
    await tester.pumpAndSettle();
    _expectLauncher();
    expect(find.text('No Recent Projects'), findsOneWidget);
    expect(find.byTooltip('Maximize'), findsNothing);
    expect(picks, isEmpty);

    await pressLauncherButton(tester);
    _expectWorkspace();
    expect(picks, ['choose']);
    expect(windowModes, [false]);

    final editor = tester
        .widget<ProjectEditor>(find.byType(ProjectEditor))
        .controller;
    await tester.runAsync(() => editor.open(project.path, 'pubspec.yaml'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(ProjectEditor),
        matching: find.byType(TextField),
      ),
      'name: unsaved_project\n',
    );
    final other = Directory('${fixture.path}${separator}other')..createSync();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      filePickerChannel,
      (call) async => other.path,
    );
    await tester.tap(find.byKey(const ValueKey('workspace-menu')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Open Project…'));
      // MenuAnchor dispatches the command after closing its overlay.
      await tester.pumpAndSettle();
      for (
        var attempt = 0;
        attempt < 100 && find.byType(AlertDialog).evaluate().isEmpty;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pumpAndSettle();
      }
      expect(
        find.text('Save changes before closing the project?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
    await tester.pumpAndSettle();
    expect(editor.openText('pubspec.yaml'), 'name: unsaved_project\n');
    final home = find.byTooltip('Close workspace');
    expect(home, findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('caption-Close workspace')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(home);
    await tester.pumpAndSettle();
    expect(
      find.text('Save changes before closing the project?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    _expectWorkspace();
    expect(editor.hasUnsavedChanges, isTrue);

    await tester.tap(home);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    _expectLauncher();
    expect(windowModes, [false, true]);
    expect(pubspec.readAsStringSync(), 'name: test_project\n');
    expect(find.text('No Recent Projects'), findsNothing);

    final recent = find.ancestor(
      of: find.text('test-project'),
      matching: find.byType(InkWell),
    );
    final reopen = tester.widget<InkWell>(recent.first).onTap!;
    await tester.runAsync(() => Future<void>.sync(reopen));
    await tester.pumpAndSettle();
    _expectWorkspace();
    expect(picks, ['choose']);
    expect(windowModes, [false, true, false]);
  });

  testWidgets('cancelling the folder picker leaves the launcher open', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 520);
    addTearDown(tester.view.reset);
    final picks = _mockProjectPicker(tester, null);
    await tester.pumpWidget(PomeCode(recentProjects: RecentProjectsStore()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Existing Project…'));
    await tester.pumpAndSettle();
    _expectLauncher();
    expect(find.text('No Recent Projects'), findsOneWidget);
    expect(picks, ['choose']);
  });

  testWidgets('clones a local repository and opens its project', (
    tester,
  ) async {
    final git = Platform.isWindows ? 'git.exe' : 'git';
    try {
      Process.runSync(git, ['--version']);
    } on ProcessException {
      markTestSkipped('Git is not on PATH.');
      return;
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(780, 470);
    addTearDown(tester.view.reset);
    final fixture = Directory.systemTemp.createTempSync('pome-launcher-clone-');
    addTearDown(() => fixture.deleteSync(recursive: true));
    final source = Directory('${fixture.path}/sample')..createSync();
    final destination = Directory('${fixture.path}/projects')..createSync();
    const contents = 'name: cloned_fixture\n';
    File('${source.path}/pubspec.yaml').writeAsStringSync(contents);
    for (final arguments in [
      ['init', '--quiet'],
      ['add', 'pubspec.yaml'],
      [
        '-c',
        'user.name=PomeCode Fixture',
        '-c',
        'user.email=pomecode@example.invalid',
        'commit',
        '--quiet',
        '-m',
        'Create fixture',
      ],
    ]) {
      final result = Process.runSync(
        git,
        arguments,
        workingDirectory: source.path,
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }
    final windowModes = <bool>[];
    final picks = _mockProjectPicker(
      tester,
      destination.path,
      windowModes: windowModes,
    );
    final history = RecentProjectsStore();
    await tester.pumpWidget(PomeCode(recentProjects: history));
    await tester.pumpAndSettle();

    final launcher = tester.widget<ProjectLauncher>(
      find.byType(ProjectLauncher),
    );
    await tester.runAsync(() async {
      final opened = Future<void>.sync(launcher.onClone!);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ProjectEditor), findsNothing);
      await tester.enterText(find.byType(TextField).first, source.path);
      await tester.tap(find.text('Browse…'));
      await tester.pump();
      final clone = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Clone'),
      );
      await Future<void>.sync(clone.onPressed!);
      await opened;
    });
    await tester.pumpAndSettle();

    expect(windowModes, [false]);
    tester.view.physicalSize = const Size(1060, 720);
    await tester.pumpAndSettle();
    _expectWorkspace();
    expect(picks, ['choose']);
    final folder = Directory('${destination.path}/sample');
    expect(
      File('${folder.path}/pubspec.yaml')
          .readAsStringSync()
          .replaceAll('\r\n', '\n'),
      contents,
    );
    expect((await history.load()).single.name, 'sample');
  });
}

List<String> _mockProjectPicker(
  WidgetTester tester,
  String? path, {
  List<bool>? windowModes,
}) {
  final picks = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(windowChannel, (call) async {
    if (call.method == 'setLauncherMode') {
      windowModes?.add(call.arguments as bool);
    }
    return call.method == 'configureBackdrop' ? false : null;
  });
  messenger.setMockMethodCallHandler(filePickerChannel, (call) async {
    picks.add(call.method);
    return call.method == 'choose' ? path : null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(filePickerChannel, null);
    messenger.setMockMethodCallHandler(windowChannel, null);
  });
  return picks;
}

void _expectLauncher() {
  expect(find.byType(ProjectLauncher), findsOneWidget);
  expect(find.text('Open Existing Project…'), findsOneWidget);
  expect(find.text('Create New Project…'), findsOneWidget);
  expect(find.byType(ProjectEditor), findsNothing);
  expect(find.byType(BuildConsole), findsNothing);
  expect(find.byTooltip('Build iOS'), findsNothing);
  expect(find.byTooltip('Run on iPhone'), findsNothing);
}

void _expectWorkspace() {
  expect(find.byType(ProjectLauncher), findsNothing);
  expect(find.byType(ProjectEditor), findsOneWidget);
  expect(find.byType(BuildConsole), findsNothing);
  expect(find.byKey(const ValueKey('workspace-nav-Builds')), findsOneWidget);
  expect(find.byKey(const ValueKey('workspace-nav-Devices')), findsOneWidget);
}
