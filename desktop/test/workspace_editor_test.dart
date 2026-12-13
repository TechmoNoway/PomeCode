import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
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
import 'package:pomecode_desktop/source_buffer.dart';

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
    final calls = <String>[];
    messenger.setMockMethodCallHandler(windowChannel, (call) async {
      calls.add(call.method);
      return call.method == 'configureBackdrop' ? false : null;
    });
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
    expect(find.byTooltip('Workspace actions'), findsOneWidget);
    expect(find.byType(BuildConsole), findsNothing);
    expect(
      Theme.of(tester.element(find.byType(ProjectEditor))).brightness,
      Brightness.dark,
    );

    final tree = tester.state(find.byType(ProjectTree));
    await tester.tap(find.byTooltip('Workspace actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SubmenuButton, 'View'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Dependencies'));
      await tester.pumpAndSettle();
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
    final footer = find.byKey(const ValueKey('workspace-status-bar'));
    final hidePanel = find.descendant(
      of: footer,
      matching: find.byTooltip('Hide bottom panel'),
    );
    await tester.tap(hidePanel);
    await tester.pumpAndSettle();

    final editorFinder = find.byType(ProjectEditor);
    final editor = tester.widget<ProjectEditor>(editorFinder).controller;
    final editorPane = tester.getRect(editorFinder);
    await tester.tap(find.byKey(const ValueKey('workspace-nav-Builds')));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(BuildConsole)), editorPane);
    expect(editorFinder.hitTestable(), findsNothing);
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
        .widget<EditableText>(
          find.descendant(
            of: find.byType(ProjectEditor),
            matching: find.byType(EditableText),
          ),
        )
        .controller;
    expect(buffer.text, source);
    expect(buffer.selection.baseOffset, source.indexOf('let second') + 4);
    expect(console.log.text, warning);
    final tabs = find.byType(ProjectEditorTabs);
    expect(
      find.descendant(of: tabs, matching: find.text('LocalPod.swift')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tabs, matching: find.text('Builds')),
      findsOneWidget,
    );
    expect(editorFinder.hitTestable(), findsOneWidget);
    final caption = find.byType(WorkspaceWindowControls);
    expect(tester.getCenter(caption), const Offset(49, 24));
    expect(
      tester.getTopLeft(tabs).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(caption).dy),
    );
    expect(tester.getCenter(find.byTooltip('Close workspace')).dx, 25);
    expect(tester.getCenter(find.byTooltip('Enter full screen')).dx, 49);
    expect(tester.getCenter(find.byTooltip('Minimize')).dx, 73);
    await tester.tap(find.byTooltip('Minimize'));
    await tester.tap(find.byTooltip('Enter full screen'));
    await tester.pumpAndSettle();
    expect(calls, containsAllInOrder(['minimize', 'toggleFullscreen']));
    Future<void> windowEvent(String event, Object value) async {
      await messenger.handlePlatformMessage(
        windowChannel.name,
        windowChannel.codec.encodeMethodCall(MethodCall(event, value)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await windowEvent('fullscreenChanged', true);
    expect(find.byTooltip('Exit full screen'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(calls.where((v) => v == 'toggleFullscreen'), hasLength(2));
    await windowEvent('fullscreenChanged', false);
    await windowEvent('windowControlsChanged', 'windows');
    expect(tester.getCenter(find.byTooltip('Maximize')).dx, 1130 - 66);
    expect(find.byTooltip('Enter full screen'), findsNothing);
    await windowEvent('windowControlsChanged', 'lights');
    expect(tester.getCenter(find.byTooltip('Enter full screen')).dx, 49);
    final gutter = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SourceLineNumbers,
    );
    final firstLine = tester.getTopLeft(gutter) + const Offset(10, 8);
    await tester.tapAt(firstLine);
    await tester.pump();
    expect(editor.breakpointArguments, ['Vendor/LocalPod.swift:1']);
    await tester.tapAt(firstLine);
    await tester.pump();
    expect(editor.breakpointArguments, isEmpty);

    final before = tester.getRect(editorFinder);
    final footerBounds = tester.getRect(footer);
    await tester.tap(find.byTooltip('Show bottom panel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workspace-panel-warnings')));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('workspace-bottom-panel'));
    final initialHeight = tester.getSize(panel).height;
    expect(initialHeight, lessThan(before.height / 2));
    final splitter = find.byKey(const ValueKey('studio-resize-output'));
    await tester.drag(splitter, const Offset(0, -72));
    await tester.pumpAndSettle();
    expect(tester.getSize(panel).height, greaterThan(initialHeight + 30));
    expect(editor.selectedPath, 'Vendor/LocalPod.swift');
    expect(tester.getRect(editorFinder).bottom, tester.getRect(panel).top);
    expect(tester.getRect(footer), footerBounds);
    expect(tester.state(find.byType(ProjectTree)), same(tree));
    expect(find.text('LocalPod · 1'), findsOneWidget);
    await tester.tap(find.textContaining(warning).hitTestable());
    await tester.pumpAndSettle();
    expect(editor.selectedPath, 'Vendor/LocalPod.swift');
    expect(panel.hitTestable(), findsOneWidget);

    await tester.tap(hidePanel);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(tester.getRect(editorFinder), before);

    final field = find.descendant(
      of: editorFinder,
      matching: find.byType(TextField),
    );
    const draft = '$source// draft';
    await tester.enterText(field, draft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    expect(editor.breakpointArguments, ['Vendor/LocalPod.swift:5']);
    await tester.tap(find.byTooltip('Canvas'));
    await tester.pumpAndSettle();
    expect(find.text('Preview paused'), findsOneWidget);
    await tester.tap(find.text('Inspector'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    for (final width in [1366, 950, 949, 900, 899, 585, 584, 540, 380, 1130]) {
      tester.view.physicalSize = Size(width.toDouble(), 650);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
      expect(editor.isDirty('Vendor/LocalPod.swift'), isTrue);
      expect(editor.openText('Vendor/LocalPod.swift'), draft);
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ProjectTree>(find.byType(ProjectTree))
          .filterFocus!
          .hasFocus,
      isTrue,
    );
    expect(editor.breakpointArguments, ['Vendor/LocalPod.swift:5']);
  });
}
