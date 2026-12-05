import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/appearance.dart';
import 'package:pomecode_desktop/project_launcher.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/recent_projects.dart';

void main() {
  testWidgets('welcome controls align to the reference window', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(762, 474);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: workspaceTheme(Brightness.dark),
        home: ProjectLauncher(
          version: '0.1.0',
          recent: const [],
          loadingRecents: false,
          busy: false,
          onCreate: () {},
          onClone: () {},
          onBrowse: () {},
          onOpenPath: (_) {},
          onOpenRecent: (_) {},
          onRemoveRecent: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final logo = tester.getRect(find.byType(Image));
    expect(logo.size, const Size.square(108));
    expect(logo.left, closeTo(183, 1));
    expect(logo.top, closeTo(66, 2));
    expect(tester.getCenter(find.byTooltip('Close')), const Offset(21, 21));
    expect(tester.getCenter(find.text('Version 0.1.0')).dx, 237);
    expect(
      tester.getCenter(find.text('No Recent Projects')),
      const Offset(618, 237),
    );
    final buttons = find.byType(TextButton);
    for (var i = 0; i < 3; i++) {
      final rect = tester.getRect(buttons.at(i));
      expect(rect.left, closeTo(58, 1));
      expect(rect.top, closeTo(296 + 45 * i, 2));
      expect(rect.size, const Size(358, 38));
    }
  });

  testWidgets('desktop move begins only on exposed launcher background', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(762, 474);
    addTearDown(tester.view.reset);
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(windowChannel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(windowChannel, null));
    const project = RecentProject(path: 'folder/example', flutter: true);
    await tester.pumpWidget(
      MaterialApp(
        home: ProjectLauncher(
          recent: const [project],
          loadingRecents: false,
          busy: false,
          onBrowse: () => calls.add('browse'),
          onOpenPath: (_) {},
          onOpenRecent: (_) => calls.add('recent'),
          onRemoveRecent: (_) => calls.add('remove'),
        ),
      ),
    );
    Future<void> mouseClick(Offset at) async {
      final gesture = await tester.startGesture(
        at,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.up();
      await tester.pump();
    }

    for (final point in const [
      Offset(300, 20),
      Offset(35, 270),
      Offset(237, 337),
      Offset(600, 360),
    ]) {
      await mouseClick(point);
    }
    expect(calls, List.filled(4, 'dragLauncher'));
    calls.clear();
    for (final target in [
      find.byType(Image),
      find.text('PomeCode'),
      find.text('Create New Project…'),
      find.text('Open Existing Project…'),
      find.text('example'),
      find.byTooltip('Remove from recent projects'),
      find.byTooltip('Close'),
    ]) {
      await mouseClick(tester.getCenter(target));
    }
    expect(calls, ['browse', 'recent', 'remove', 'close']);
    calls.clear();
    await tester.tapAt(const Offset(35, 270), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('Enter folder path'), findsOneWidget);
    await mouseClick(const Offset(60, 200));
    expect(calls, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('manual paths and recent removal work in a short narrow window', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 280);
    addTearDown(tester.view.reset);
    const project = RecentProject(
      path: r'C:\Projects\One folder with a long name\Flutter Example',
      flutter: true,
    );
    String? openedPath;
    RecentProject? removed;
    await tester.pumpWidget(
      AppearancePreferences(
        mode: ThemeMode.dark,
        acrylic: false,
        transparency: 60,
        panelOpacity: 70,
        previewLevel: (_, _) {},
        saveLevel: (_, _) async {},
        clearPreview: () {},
        child: MaterialApp(
          theme: workspaceTheme(Brightness.dark),
          home: Scaffold(
            body: ProjectLauncher(
              recent: const [project],
              loadingRecents: false,
              busy: false,
              onBrowse: () {},
              onOpenPath: (path) => openedPath = path,
              onOpenRecent: (_) {},
              onRemoveRecent: (value) => removed = value,
            ),
          ),
        ),
      ),
    );

    await tester.tapAt(const Offset(150, 60), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    final manualPath = find.text('Enter folder path');
    await tester.ensureVisible(manualPath);
    await tester.tap(manualPath);
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    await tester.ensureVisible(field);
    await tester.enterText(field, '  ${project.path}  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(openedPath, project.path);

    final remove = find.byTooltip('Remove from recent projects');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    expect(removed, same(project));
    expect(tester.takeException(), isNull);
  });
}
