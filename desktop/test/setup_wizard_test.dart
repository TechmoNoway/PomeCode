import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/appearance.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/language.dart';
import 'package:pomecode_desktop/main.dart';
import 'package:pomecode_desktop/project_launcher.dart';
import 'package:pomecode_desktop/recent_projects.dart';
import 'package:pomecode_desktop/setup_progress.dart';
import 'package:pomecode_desktop/setup_wizard.dart';
import 'package:pomecode_desktop/system_requirements.dart';

void main() {
  test(
    'checkpoints survive restart and invalid data does not block startup',
    () async {
      final dir = await Directory.systemTemp.createTemp('pome-setup-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/setup.json');
      final store = await SetupStore.load(file);
      expect(store.progress.status, SetupStatus.active);
      expect(
        (await SetupStore.load(file, configured: true)).progress.status,
        SetupStatus.finished,
      );
      await store.save(
        store.progress.move(SetupStep.requirements, choice: SetupPath.existing),
      );
      final resumed = await SetupStore.load(file, configured: true);
      expect(resumed.progress.step, SetupStep.requirements);
      expect(resumed.progress.path, SetupPath.existing);
      await resumed.save(resumed.progress.dismiss(SetupStatus.skipped));
      expect(
        (await SetupStore.load(file)).progress.status,
        SetupStatus.skipped,
      );
      await resumed.save(resumed.progress.dismiss(SetupStatus.finished));
      expect(
        (await SetupStore.load(file)).progress.status,
        SetupStatus.finished,
      );
      for (final corrupt in [
        '{',
        '[]',
        '{"version":1,"step":"nextSteps","status":"active"}',
      ]) {
        await file.writeAsString(corrupt);
        expect((await SetupStore.load(file)).progress.step, SetupStep.welcome);
      }
    },
  );

  test(
    'Windows results distinguish missing, unknown and informational data',
    () {
      final checks = systemChecks({
        'freeMemory': 2097152,
        'totalMemory': 4194304,
        'freeSpace': 1073741824,
        'ssh': false,
        'internet': true,
        'virtualization': false,
        'hypervisor': true,
      });
      SystemCheck findCheck(String label) =>
          checks.singleWhere((c) => c.label == label);
      expect(findCheck('OpenSSH Client').state, CheckState.attention);
      expect(findCheck('Processor').state, CheckState.unknown);
      expect(findCheck('Virtualization').value, 'Hypervisor detected');
      expect(findCheck('Memory available').value, '2.0 / 4.0 GiB');
      expect(findCheck('Free storage').value, '1.0 GiB');
      expect(findCheck('Internet').state, CheckState.ready);
    },
  );

  void resize(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(762, 474);
    addTearDown(tester.view.reset);
  }

  Widget wizard(
    SetupStore store,
    Future<List<SystemCheck>> Function() probe, {
    bool vi = false,
  }) => MaterialApp(
    theme: workspaceTheme(vi ? Brightness.dark : Brightness.light),
    locale: Locale(vi ? 'vi' : 'en'),
    supportedLocales: supportedLanguages,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Scaffold(
      body: SetupWizard(store: store, probe: probe, onExit: () {}),
    ),
  );

  testWidgets(
    'first launch, skip, reopen from launcher and resume on restart',
    (tester) async {
      resize(tester);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(windowChannel, (call) async => null);
      addTearDown(
        () => messenger.setMockMethodCallHandler(windowChannel, null),
      );
      final store = SetupStore();
      Future<void> launch() async {
        await tester.pumpWidget(
          PomeCode(
            key: UniqueKey(),
            setup: store,
            recentProjects: RecentProjectsStore(),
          ),
        );
        await tester.pumpAndSettle();
      }

      await launch();
      expect(find.byType(SetupWizard), findsOneWidget);
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      await launch();
      expect(find.byType(ProjectLauncher), findsOneWidget);
      await tester.tap(find.text('Setup'));
      await tester.pumpAndSettle();
      expect(store.progress.status, SetupStatus.active);
      await store.save(
        store.progress.move(SetupStep.nextSteps, choice: SetupPath.existing),
      );
      await launch();
      expect(find.text('Connect your macOS VM'), findsOneWidget);
      await tester.tap(find.text('Open PomeCode'));
      await tester.pumpAndSettle();
      expect(store.progress.status, SetupStatus.finished);
      await launch();
      expect(find.byType(ProjectLauncher), findsOneWidget);
    },
  );

  testWidgets('handles waiting, failure, retry, back and path change', (
    tester,
  ) async {
    resize(tester);
    final pending = Completer<List<SystemCheck>>();
    final store = SetupStore();
    var calls = 0;
    await tester.pumpWidget(
      wizard(store, () async {
        if (++calls == 1) return pending.future;
        return systemChecks({'ssh': false});
      }),
    );
    await tester.tap(find.text('Set up a new environment'));
    await tester.pump();
    expect(find.text('Checking this PC…'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    pending.completeError(const FormatException());
    await tester.pumpAndSettle();
    expect(find.textContaining('Windows checks failed'), findsOneWidget);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('Missing from PATH'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Prepare a macOS VM'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Connect an existing environment'));
    await tester.pumpAndSettle();
    expect(store.progress.path, SetupPath.existing);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Connect your macOS VM'), findsOneWidget);
    expect(calls, 4);
  });

  testWidgets('resuming a skipped check runs it exactly once', (tester) async {
    resize(tester);
    final store = SetupStore(
      progress: const SetupProgress(
        step: SetupStep.requirements,
        path: SetupPath.create,
        status: SetupStatus.skipped,
      ),
    );
    var calls = 0;
    await tester.pumpWidget(
      wizard(store, () async {
        calls++;
        return systemChecks({'ssh': true});
      }),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(store.progress.status, SetupStatus.active);
    expect(find.text('Found'), findsOneWidget);
  });

  testWidgets(
    'Vietnamese, keyboard navigation and resize preserve the active check',
    (tester) async {
      resize(tester);
      var calls = 0;
      final store = SetupStore();
      await tester.pumpWidget(
        wizard(store, () async {
          calls++;
          return systemChecks({
            'cpu': 'Long model name ' * 5,
            'virtualization': false,
          });
        }, vi: true),
      );
      await tester.pumpAndSettle();
      final choice = find.text('Kết nối môi trường có sẵn');
      Focus.of(tester.element(choice)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Yêu cầu hệ thống'), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final size in [
        const Size(360, 800),
        const Size(1366, 768),
        const Size(762, 474),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Tiếp tục').hitTestable(), findsOneWidget);
      }
      expect(calls, 1);
      await tester.tap(find.text('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(find.text('Kết nối máy ảo macOS'), findsOneWidget);
      expect(find.text('Mở PomeCode').hitTestable(), findsOneWidget);
    },
  );
}
