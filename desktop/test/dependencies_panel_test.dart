import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/appearance.dart';
import 'package:pomecode_desktop/dependencies_panel.dart';

void main() {
  testWidgets(
    'shows lock statuses and refreshes versions in a narrow sidebar',
    (tester) async {
      final root = Directory.systemTemp.createTempSync(
        'pome-dependency-panel-',
      );
      final separator = Platform.pathSeparator;
      final ios = Directory('${root.path}${separator}ios')..createSync();
      final pods = File('${ios.path}${separator}Podfile.lock')
        ..writeAsBytesSync([0xff]);
      final pub = File('${root.path}${separator}pubspec.lock')
        ..writeAsStringSync(_pubLock('2.4.6'));
      addTearDown(() {
        pub.deleteSync();
        pods.deleteSync();
        ios.deleteSync();
        root.deleteSync();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: workspaceTheme(Brightness.dark),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 175,
                  height: 490,
                  child: DependenciesPanel(root: root.path, flutter: true),
                ),
              ),
            ),
          ),
        );
        await _waitFor(tester, find.text('2.4.6'));
        expect(find.text('CocoaPods'), findsOneWidget);
        expect(find.text('ios/Podfile.lock'), findsOneWidget);
        expect(find.text('Could not read this lockfile.'), findsOneWidget);
        expect(find.text('Swift Package Manager'), findsOneWidget);
        expect(find.text('Lockfile not found.'), findsOneWidget);
        expect(find.text('Flutter Pub'), findsOneWidget);
        expect(find.text('pubspec.lock'), findsOneWidget);
        expect(find.text('sample_dependency_with_a_long_name'), findsOneWidget);

        pub.writeAsStringSync(_pubLock('2.4.7'));
        await tester.tap(find.byTooltip('Refresh dependencies'));
        await _waitFor(tester, find.text('2.4.7'));
        expect(find.text('2.4.6'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    },
  );
}

String _pubLock(String version) =>
    '''packages:
  sample_dependency_with_a_long_name:
    dependency: "direct main"
    description:
      name: sample_dependency_with_a_long_name
      url: "https://pub.dev"
    source: hosted
    version: "$version"
sdks:
  dart: ">=3.4.0 <4.0.0"
''';

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 50; attempt++) {
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(finder, findsOneWidget);
}
