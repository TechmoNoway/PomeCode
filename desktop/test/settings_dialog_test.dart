import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/appearance.dart';
import 'package:pomecode_desktop/build_console.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/main.dart';
import 'package:pomecode_desktop/recent_projects.dart';
import 'package:pomecode_desktop/settings_view.dart';

import 'launcher_test_support.dart';

void main() {
  testWidgets(
    'drag previews the actual glass layers and saves only on release',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 760);
      addTearDown(tester.view.reset);
      final writes = <MethodCall>[];
      var reject = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowChannel,
        (call) async {
          if (call.method == 'configureBackdrop') return true;
          writes.add(call);
          if (reject) throw PlatformException(code: 'preferences');
          return null;
        },
      );
      await tester.pumpWidget(
        PomeCode(
          initialAppearance: ThemeMode.dark,
          initialTransparency: 64,
          initialPanelOpacity: 78,
          recentProjects: RecentProjectsStore(),
        ),
      );
      await tester.pumpAndSettle();
      await openLauncherSettings(tester);
      await tester.pumpAndSettle();
      final sliders = find.byType(Slider);
      double windowTint() {
        final backdrop = find.byType(WorkspaceBackdrop).first;
        final box = tester.widget<ColoredBox>(
          find
              .descendant(of: backdrop, matching: find.byType(ColoredBox))
              .first,
        );
        return box.color.a;
      }

      double paneOpacity(String label) {
        final panel = find
            .ancestor(of: find.text(label), matching: find.byType(ColoredBox))
            .first;
        return tester.widget<ColoredBox>(panel).color.a;
      }

      double dialogTint() {
        final dialog = find.byWidgetPredicate(
          (w) => w is GlassPanel && w.dialog,
        );
        return tester
            .widget<Material>(
              find
                  .descendant(of: dialog, matching: find.byType(Material))
                  .first,
            )
            .color!
            .a;
      }

      expect(paneOpacity('PomeCode'), closeTo(0.78, 0.001));
      expect(paneOpacity('No Recent Projects'), closeTo(0.39, 0.001));
      expect(windowTint(), closeTo(0.36, 0.001));
      expect(dialogTint(), closeTo(0.78, 0.001));
      final first = await tester.startGesture(tester.getCenter(sliders.first));
      await first.moveBy(const Offset(70, 0));
      await tester.pump();
      final transparency = tester.widget<Slider>(sliders.first).value.round();
      expect(transparency, isNot(64));
      expect(windowTint(), closeTo(1 - transparency / 100, 0.001));
      expect(dialogTint(), closeTo(0.78, 0.001));
      expect(writes, isEmpty);
      await first.up();
      await tester.pumpAndSettle();
      expect(writes.single.method, 'setTransparency');
      expect(writes.single.arguments, transparency);
      final second = await tester.startGesture(tester.getCenter(sliders.last));
      await second.moveBy(const Offset(-70, 0));
      await tester.pump();
      final opacity = tester.widget<Slider>(sliders.last).value.round();
      expect(paneOpacity('PomeCode'), closeTo(opacity / 100, 0.001));
      expect(paneOpacity('No Recent Projects'), closeTo(opacity / 200, 0.001));
      expect(dialogTint(), closeTo(opacity / 100, 0.001));
      expect(windowTint(), closeTo(1 - transparency / 100, 0.001));
      await second.up();
      await tester.pumpAndSettle();
      expect(writes.last.method, 'setPanelOpacity');
      expect(writes.last.arguments, opacity);
      reject = true;
      await tester.tapAt(tester.getCenter(sliders.last) + const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(dialogTint(), closeTo(opacity / 100, 0.001));
      expect(find.text('Could not save the preference.'), findsOneWidget);
    },
  );

  testWidgets(
    'settings floats over the project and follows saved preferences',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1060, 720);
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      final fixture = Directory.systemTemp.createTempSync('pome-settings-');
      addTearDown(() => fixture.deleteSync(recursive: true));
      final separator = Platform.pathSeparator;
      final project = '${fixture.path}${separator}my-project';
      final schemes = Directory(
        [project, 'App.xcodeproj', 'xcshareddata', 'xcschemes'].join(separator),
      )..createSync(recursive: true);
      File('${schemes.path}${separator}App.xcscheme')
          .writeAsStringSync('<Scheme/>');
      messenger.setMockMethodCallHandler(
        filePickerChannel,
        (call) async => call.method == 'choose' ? project : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(filePickerChannel, null),
      );
      final writes = <String>[];
      final backdrops = <List<dynamic>>[];
      messenger.setMockMethodCallHandler(windowChannel, (call) async {
        if (call.method == 'configureBackdrop') {
          final args = call.arguments as List<dynamic>;
          backdrops.add(args);
          return args.last;
        }
        final event = {
          'setMaterial': 'materialChanged',
          'setAppearance': 'appearanceChanged',
          'setLanguage': 'languageChanged',
          'setWindowControls': 'windowControlsChanged',
        }[call.method];
        if (event != null) {
          writes.add('${call.method}=${call.arguments}');
          await messenger.handlePlatformMessage(
            windowChannel.name,
            windowChannel.codec.encodeMethodCall(
              MethodCall(event, call.arguments),
            ),
            (_) {},
          );
        }
        return null;
      });
      await tester.pumpWidget(
        PomeCode(initialAcrylic: false, recentProjects: RecentProjectsStore()),
      );
      await tester.pumpAndSettle();
      await pressLauncherButton(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.comma);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('my-project'), findsOneWidget);
      expect(find.text('my-project').hitTestable(), findsNothing);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      expect(
        tester
            .widgetList<Slider>(find.byType(Slider))
            .every((s) => s.onChanged == null),
        isTrue,
      );
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(backdrops.last, [false, true]);
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(backdrops.last, [true, true]);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(backdrops.last, [true, false]);
      final controls = find.byKey(const ValueKey('windows-controls'));
      await tester.ensureVisible(controls);
      await tester.pumpAndSettle();
      await tester.tap(controls);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(controls).value, isTrue);
      await tester.tap(find.byTooltip('Language'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiếng Việt'));
      await tester.pumpAndSettle();
      expect(find.text('Ngôn ngữ ứng dụng'), findsOneWidget);
      expect(writes, [
        'setMaterial=acrylic',
        'setAppearance=dark',
        'setMaterial=solid',
        'setWindowControls=windows',
        'setLanguage=vi',
      ]);
      await tester.tap(find.byTooltip('Kết nối macOS'));
      await tester.pumpAndSettle();
      final connection = find.byType(SettingsView);
      for (final label in [
        'Mở console macOS',
        'Kiểm tra kết nối',
        'Yêu cầu quyền ghi màn hình',
      ]) {
        expect(
          find.descendant(of: connection, matching: find.text(label)),
          findsOneWidget,
        );
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsView), findsNothing);
      expect(find.text('my-project'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('studio-scheme')),
          matching: find.text('App'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('studio-device')),
          matching: find.text('Tự động'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Tác vụ workspace'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('menu-project-settings')));
      await tester.pumpAndSettle();
      expect(find.text('Scheme dùng chung'), findsOneWidget);
    },
  );

  testWidgets('compact dialog closes with its close button and outside click', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 280);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      windowChannel,
      (_) async => false,
    );
    await tester.pumpWidget(PomeCode(recentProjects: RecentProjectsStore()));
    await tester.pumpAndSettle();
    await openLauncherSettings(tester);
    await tester.pumpAndSettle();
    expect(
      ModalRoute.of(tester.element(find.byType(SettingsView)))!
          .transitionDuration,
      Duration.zero,
    );
    await tester.tap(find.byTooltip('Close settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsView), findsNothing);
    await openLauncherSettings(tester);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(3, 100));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsView), findsNothing);
  });
}

Future<void> openLauncherSettings(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.comma);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}
