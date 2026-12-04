import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/build_console.dart';
import 'package:pomecode_desktop/desktop_window.dart';
import 'package:pomecode_desktop/main.dart';
import 'package:pomecode_desktop/project_tree.dart';
import 'package:pomecode_desktop/recent_projects.dart';
import 'package:pomecode_desktop/scheme_picker.dart';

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
    final picker = find.byType(SchemePicker);
    expect(tester.widget<SchemePicker>(picker).schemes, ['App Dev', 'App QA']);
    expect(tester.widget<SchemePicker>(picker).selected, isNull);
    expect(tester.widget<SchemePicker>(picker).flutter, isFalse);
    expect(Theme.of(tester.element(picker)).brightness, Brightness.dark);

    await tester.tap(
      find.descendant(
        of: picker,
        matching: find.byType(DropdownButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('App QA').last);
    await tester.pumpAndSettle();

    expect(tester.widget<SchemePicker>(picker).selected, 'App QA');
    expect(
      tester.getCenter(picker).dy,
      tester.getCenter(find.text('Build iOS')).dy,
    );
    expect(find.text('Run on iPhone'), findsOneWidget);
  });
}
