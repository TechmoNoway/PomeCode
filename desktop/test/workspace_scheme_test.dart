import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/build_console.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/main.dart';
import 'package:pomecode_desktop/project_editor.dart';
import 'package:pomecode_desktop/project_tree.dart';
import 'package:pomecode_desktop/recent_projects.dart';

import 'launcher_test_support.dart';

void main() {
  testWidgets('opens an Xcode bundle and selects a shared scheme offline', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1340, 800);
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('pome-schemes-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final separator = Platform.pathSeparator;
    final schemeDirectory = Directory(
      [
        directory.path,
        'Example.xcodeproj',
        'xcshareddata',
        'xcschemes',
      ].join(separator),
    )..createSync(recursive: true);
    Directory('${directory.path}${separator}Other.xcodeproj').createSync();
    for (final name in ['App Dev', 'App QA']) {
      File('${schemeDirectory.path}$separator$name.xcscheme')
          .writeAsStringSync('<Scheme/>');
    }
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(windowChannel, (_) async => false);
    messenger.setMockMethodCallHandler(
      filePickerChannel,
      (call) async =>
          call.method == 'choose' ? schemeDirectory.parent.parent.path : null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(windowChannel, null);
      messenger.setMockMethodCallHandler(filePickerChannel, null);
    });

    await tester.pumpWidget(
      PomeCode(
        initialAppearance: ThemeMode.dark,
        recentProjects: RecentProjectsStore(),
      ),
    );
    await tester.pumpAndSettle();
    await pressLauncherButton(tester);

    expect(
      tester.widget<ProjectTree>(find.byType(ProjectTree)).root,
      directory.resolveSymbolicLinksSync(),
    );
    final summary = find.text('Choose a scheme · Automatic');
    expect(Theme.of(tester.element(summary)).brightness, Brightness.dark);
    expect(find.byType(BuildConsole), findsNothing);
    expect(tester.getRect(find.byTooltip('Show bottom panel')).right, 1332);

    final devices = find.byKey(const ValueKey('workspace-nav-Devices'));
    final tabs = find.byType(ProjectEditorTabs);
    await tester.tap(devices);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: tabs, matching: find.text('Devices')),
      findsOneWidget,
    );
    expect(find.text('App Dev'), findsOneWidget);
    expect(find.text('Simulator'), findsOneWidget);
    expect(find.text('Flutter default'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'App QA'));
    await tester.pumpAndSettle();

    expect(find.text('App QA'), findsOneWidget);
    expect(find.text('App QA · Automatic'), findsOneWidget);
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'App QA')).selected,
      isTrue,
    );
    expect(find.byTooltip('Run on iPhone'), findsOneWidget);

    expect(find.text('No build yet'), findsOneWidget);
    expect(find.byType(MenuBar), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsOneWidget);
    expect(find.text('Project settings'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Project settings'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Find in project');
    expect(tester.widget<TextField>(search).focusNode?.hasFocus, isTrue);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(540, 580);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Workspace actions'));
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsOneWidget);
    await tester.tap(find.byTooltip('Workspace actions'));
    tester.view.physicalSize = const Size(380, 420);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workspace-nav-Builds')));
    await tester.pumpAndSettle();
    expect(find.byType(BuildConsole).hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: tabs, matching: find.text('Builds')),
      findsOneWidget,
    );
    final semantics = tester.ensureSemantics();
    try {
      await tester.tap(find.bySemanticsLabel('Close Builds').hitTestable());
    } finally {
      semantics.dispose();
    }
    await tester.pumpAndSettle();
    expect(find.byType(BuildConsole), findsNothing);
    await tester.tap(find.byTooltip('Show bottom panel'));
    await tester.pumpAndSettle();
    expect(find.byType(BuildConsole).hitTestable(), findsOneWidget);

    final navRows = [
      for (final label in ['Search', 'Files', 'Builds', 'Devices'])
        tester.getRect(find.byKey(ValueKey('workspace-nav-$label'))),
    ];
    for (var i = 0; i < navRows.length; i++) {
      expect(navRows[i].height, greaterThanOrEqualTo(28));
      if (i > 0) expect(navRows[i].top - navRows[i - 1].bottom, 4);
    }
    final status = find.byKey(const ValueKey('workspace-status-bar'));
    expect(tester.getBottomLeft(status), const Offset(0, 420));
    expect(tester.getSize(status).width, 380);
    await tester.tap(devices);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(ListTile, 'App QA').hitTestable(),
      findsOneWidget,
    );
  });
}
