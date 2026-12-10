import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/build_console.dart';
import 'package:pomecode_desktop/build_log.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/main.dart';
import 'package:pomecode_desktop/recent_projects.dart';

import 'launcher_test_support.dart';

void main() {
  test('distinguishes diagnostics, progress and plain stderr', () {
    final logged = parsePomeOutput(
      '@pome {"type":"log","source":"xcode-pods","severity":"warning",'
      '"message":"deprecated API","target":"ExamplePod",'
      '"file":"/project/Pods/Swift.swift","relativeFile":"Pods/Swift.swift",'
      '"line":22,"column":4}',
    );
    expect(logged.progress, isNull);
    expect(logged.entry?.source, BuildLogSource.xcodePods);
    expect(logged.entry?.severity, BuildLogSeverity.warning);
    expect(logged.entry?.target, 'ExamplePod');
    expect(logged.entry?.location, '/project/Pods/Swift.swift:22:4');
    expect(logged.entry?.relativeFile, 'Pods/Swift.swift');
    expect(logged.entry?.message, 'deprecated API');
    expect(
      parsePomeOutput('@pome {"message":"Building…"}').progress,
      'Building…',
    );
    expect(parsePomeOutput('@pome broken').entry?.message, '@pome broken');
    expect(
      parsePomeOutput('pome: failed').entry?.severity,
      BuildLogSeverity.error,
    );
  });

  testWidgets('filters build messages and copies the entire log', (
    tester,
  ) async {
    final log = BuildLog()
      ..append(
        const BuildLogEntry(
          'CocoaPods install warning',
          source: BuildLogSource.cocoaPods,
          severity: BuildLogSeverity.warning,
        ),
      )
      ..append(
        const BuildLogEntry(
          'Xcode compiler warning',
          source: BuildLogSource.xcodePods,
          severity: BuildLogSeverity.warning,
          file: '/project/Pods/Example.swift',
          line: 45,
          target: 'Example',
        ),
      )
      ..append(
        const BuildLogEntry(
          'Xcode linker error',
          source: BuildLogSource.xcodeApp,
          severity: BuildLogSeverity.error,
        ),
      );
    for (var i = 0; i < 700; i++) {
      log.append(BuildLogEntry('build line $i'));
    }
    String? copied;
    final messages = tester.binding.defaultBinaryMessenger;
    messages.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() {
      messages.setMockMethodCallHandler(SystemChannels.platform, null);
      log.dispose();
    });

    await _showConsole(tester, log);
    await tester.tap(find.text('All levels'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Warnings').last);
    await tester.pumpAndSettle();

    expect(find.text('CocoaPods install warning'), findsOneWidget);
    expect(find.textContaining('Xcode compiler warning'), findsOneWidget);
    expect(
      find.textContaining('/project/Pods/Example.swift:45'),
      findsOneWidget,
    );
    expect(find.text('Xcode linker error'), findsNothing);

    await tester.tap(find.text('All sources'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xcode Pods').last);
    await tester.pumpAndSettle();

    expect(find.text('CocoaPods install warning'), findsNothing);
    expect(find.textContaining('Xcode compiler warning'), findsOneWidget);
    await tester.tap(find.byTooltip('Copy full build log'));
    expect(copied, log.text);
    expect(copied!.split('\n').length, 703);
    expect(copied, startsWith('CocoaPods install warning\n'));
    expect(copied, endsWith('build line 699'));

    log.start();
    log.append(const BuildLogEntry('another build'));
    await tester.pump();
    expect(find.textContaining('Xcode compiler warning'), findsNothing);
    expect(log.text, 'another build');
  });

  testWidgets('opens mapped warning locations after source filtering', (
    tester,
  ) async {
    const app = BuildLogEntry(
      'Application warning',
      source: BuildLogSource.xcodeApp,
      severity: BuildLogSeverity.warning,
      file: '/remote/Runner/AppDelegate.swift',
      relativeFile: 'Runner/AppDelegate.swift',
      line: 9,
      column: 4,
    );
    const localPod = BuildLogEntry(
      'Local Pod warning',
      source: BuildLogSource.xcodePods,
      severity: BuildLogSeverity.warning,
      file: '/remote/plugins/LocalPod/Example.swift',
      relativeFile: 'plugins/LocalPod/Example.swift',
      line: 21,
    );
    const remotePod = BuildLogEntry(
      'Remote Pod warning',
      source: BuildLogSource.xcodePods,
      severity: BuildLogSeverity.warning,
      file: '/remote/Pods/RemotePod/Example.swift',
      target: 'RemotePod',
      line: 7,
    );
    final log = BuildLog()
      ..append(app)
      ..append(localPod)
      ..append(remotePod);
    addTearDown(log.dispose);
    final opened = <BuildLogEntry>[];

    await _showConsole(tester, log, onOpenLocation: opened.add);
    await tester.tap(find.textContaining('Application warning'));
    expect(opened, [app]);

    await tester.tap(find.text('All sources'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xcode Pods').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Application warning'), findsNothing);
    expect(find.textContaining('RemotePod/Example.swift:7'), findsOneWidget);
    await tester.tap(find.textContaining('Remote Pod warning'));
    expect(opened, [app]);
    final sourceLocation = find.byTooltip('Open source location');
    expect(sourceLocation, findsOneWidget);
    await tester.tap(sourceLocation);
    expect(opened, [app, localPod]);
  });

  testWidgets(
    'new build lines leave the log in place while reading above the tail',
    (tester) async {
      final log = BuildLog();
      addTearDown(log.dispose);
      for (var i = 0; i < 100; i++) {
        log.append(BuildLogEntry('line $i'));
      }

      await _showConsole(tester, log);
      final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
      scroll.jumpTo(100);
      await tester.pump();
      log.append(const BuildLogEntry('a new line'));
      await tester.pump();
      expect(scroll.offset, 100);
    },
  );

  testWidgets('saves the full raw log using the selected file path', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('pome-build-log-');
    final file = File('${directory.path}${Platform.pathSeparator}result.log');
    final log = BuildLog()
      ..append(const BuildLogEntry('first build line'))
      ..append(const BuildLogEntry('last build line'));
    final messages = tester.binding.defaultBinaryMessenger;
    messages.setMockMethodCallHandler(filePickerChannel, (call) async {
      expect(call.method, 'saveLog');
      return file.path;
    });
    addTearDown(() {
      messages.setMockMethodCallHandler(filePickerChannel, null);
      if (file.existsSync()) file.deleteSync();
      directory.deleteSync();
      log.dispose();
    });

    await _showConsole(tester, log);
    final save = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Save build log',
      ),
    );
    await tester.runAsync(() => (save.onPressed! as Future<void> Function())());
    expect(file.readAsStringSync(), 'first build line\nlast build line');
    expect(log.text, file.readAsStringSync());
  });

  testWidgets(
    'Build iOS checks that the selected project folder still exists',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1050, 720);
      addTearDown(tester.view.reset);
      final project = Directory.systemTemp.createTempSync(
        'pome-build-removed-',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(windowChannel, (_) async => false);
      messenger.setMockMethodCallHandler(
        filePickerChannel,
        (call) async => call.method == 'choose' ? project.path : null,
      );
      addTearDown(() {
        if (project.existsSync()) project.deleteSync();
        messenger.setMockMethodCallHandler(filePickerChannel, null);
        messenger.setMockMethodCallHandler(windowChannel, null);
      });
      await tester.pumpWidget(PomeCode(recentProjects: RecentProjectsStore()));
      await tester.pumpAndSettle();
      await pressLauncherButton(tester);
      await tester.tap(find.byTooltip('Show bottom panel'));
      await tester.pumpAndSettle();
      final footer = find.byKey(const ValueKey('workspace-status-bar'));
      final footerBounds = tester.getRect(footer);
      final console = tester.widget<BuildConsole>(find.byType(BuildConsole));
      console.log.append(const BuildLogEntry('log from last build'));
      project.deleteSync();
      await tester.pump();

      await tester.tap(find.byTooltip('Build iOS'));
      await tester.pump();
      expect(find.text('Choose an existing project folder.'), findsOneWidget);
      expect(find.text('log from last build'), findsOneWidget);
      expect(tester.getRect(footer), footerBounds);
    },
  );
}

Future<void> _showConsole(
  WidgetTester tester,
  BuildLog log, {
  ValueChanged<BuildLogEntry>? onOpenLocation,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: BuildConsole(
          log: log,
          heading: const Text('Build output'),
          onOpenLocation: onOpenLocation,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
