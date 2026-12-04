import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> pressLauncherButton(
  WidgetTester tester, [
  String label = 'Open Existing Project…',
]) async {
  final button = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
  );
  final press = tester.widget<ButtonStyleButton>(button).onPressed!;
  await tester.runAsync(() => Future<void>.sync(press));
  await tester.pumpAndSettle();
}
