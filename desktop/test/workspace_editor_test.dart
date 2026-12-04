import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/build_console.dart';
import 'package:pomecode_desktop/build_log.dart';
import 'package:pomecode_desktop/dependencies_panel.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/main.dart';
import 'package:pomecode_desktop/project_dependencies.dart';
import 'package:pomecode_desktop/project_editor.dart';
import 'package:pomecode_desktop/project_tree.dart';
import 'package:pomecode_desktop/recent_projects.dart';

import 'launcher_test_support.dart';

void main() {
  testWidgets('opens a project and jumps from a Pods warning to its source', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1130, 800);
    addTearDown(tester.view.reset);
    final project = Directory.systemTemp.createTempSync('pome-workspace-');
    addTearDown(() => project.deleteSync(recursive: true));
    final separator = Platform.pathSeparator;
    final folder = Directory('${project.path}${separator}Vendor');
    folder.createSync();
    const source = 'import UIKit\n\nlet first = 1\nlet second = 2\n';
    File('${folder.path}${separator}LocalPod.swift').writeAsStringSync(source);
    File('${project.path}${separator}Podfile.lock')
        .writeAsStringSync('PODS:\n  - LocalPod (7.2.1)\n');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(windowChannel, (_) async => false);
    messenger.setMockMethodCallHandler(
      filePickerChannel,
      (call) async => call.method == 'choose' ? project.path : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(filePickerChannel, null),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(windowChannel, null));

    await tester.pumpWidget(
      PomeCode(
        initialAppearance: ThemeMode.dark,
        recentProjects: RecentProjectsStore(),
      ),
    );
    await tester.pumpAndSettle();
    await pressLauncherButton(tester);

    expect(find.byType(ProjectTree), findsOneWidget);
    expect(find.text('Open macOS Console'), findsOneWidget);
    expect(find.text('Build iOS'), findsOneWidget);
    expect(find.text('Run on iPhone'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(BuildConsole)).dy,
      greaterThan(tester.getBottomLeft(find.byType(ProjectEditor)).dy),
    );
    expect(
      Theme.of(tester.element(find.byType(ProjectEditor))).brightness,
      Brightness.dark,
    );

    final tree = tester.state(find.byType(ProjectTree));
    await tester.runAsync(() async {
      await tester.tap(find.text('Dependencies'));
      await tester.pump();
      final lockfiles = find.descendant(
        of: find.byType(DependenciesPanel),
        matching: find.byType(FutureBuilder<List<DependencyLockfile>>),
      );
      await tester
          .widget<FutureBuilder<List<DependencyLockfile>>>(lockfiles)
          .future;
    });
    await tester.pumpAndSettle();
    expect(find.text('CocoaPods'), findsOneWidget);
    expect(find.text('7.2.1'), findsOneWidget);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(ProjectTree)), same(tree));

    final console = tester.widget<BuildConsole>(find.byType(BuildConsole));
    const warning = 'LocalPod.swift:4:5: warning: deprecated API';
    console.log.append(
      const BuildLogEntry(
        warning,
        source: BuildLogSource.xcodePods,
        severity: BuildLogSeverity.warning,
        target: 'LocalPod',
        file: '/private/var/pome-build/source/Vendor/LocalPod.swift',
        relativeFile: 'Vendor/LocalPod.swift',
        line: 4,
        column: 5,
      ),
    );
    await tester.pumpAndSettle();

    final editor = tester
        .widget<ProjectEditor>(find.byType(ProjectEditor))
        .controller;
    await tester.runAsync(() async {
      final opened = Completer<void>();
      void observe() {
        if (!opened.isCompleted &&
            editor.selectedPath == 'Vendor/LocalPod.swift') {
          opened.complete();
        }
      }

      editor.addListener(observe);
      try {
        await tester.tap(find.textContaining(warning));
        await opened.future.timeout(const Duration(seconds: 5));
      } finally {
        editor.removeListener(observe);
      }
    });
    await tester.pumpAndSettle();

    final buffer = tester
        .widget<EditableText>(find.byType(EditableText))
        .controller;
    expect(buffer.text, source);
    expect(buffer.selection.baseOffset, source.indexOf('let second') + 4);
    expect(console.log.text, warning);
  });
}
