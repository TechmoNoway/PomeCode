import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/scheme_picker.dart';

void main() {
  testWidgets('selects a discovered scheme and keeps a manual selection', (
    tester,
  ) async {
    final changed = <String>[];
    await _showPicker(
      tester,
      SchemePicker(
        schemes: const ['Runner', 'Runner'],
        selected: 'Manual',
        flutter: false,
        loading: false,
        onChanged: changed.add,
      ),
    );
    expect(_dropdown(tester).value, 'Manual');
    expect(_dropdown(tester).items!.map((item) => item.value), [
      'Runner',
      'Manual',
    ]);

    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Runner').last);
    await tester.pumpAndSettle();
    expect(changed, ['Runner']);
  });

  testWidgets('Flutter default is distinct from discovered flavors', (
    tester,
  ) async {
    final changed = <String>[];
    await _showPicker(
      tester,
      SchemePicker(
        schemes: const ['staging'],
        selected: 'staging',
        flutter: true,
        loading: false,
        onChanged: changed.add,
      ),
    );
    expect(_dropdown(tester).items!.map((item) => item.value), ['', 'staging']);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flutter default').last);
    await tester.pumpAndSettle();
    expect(changed, ['']);
  });

  testWidgets('loading keeps the selection and disables changes', (
    tester,
  ) async {
    await _showPicker(
      tester,
      SchemePicker(
        schemes: const ['Runner'],
        selected: 'Runner',
        flutter: false,
        loading: true,
        onChanged: (_) => fail('Loading picker should be disabled'),
      ),
    );
    expect(_dropdown(tester).value, 'Runner');
    expect(_dropdown(tester).onChanged, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}

DropdownButton<String> _dropdown(WidgetTester tester) =>
    tester.widget(find.byType(DropdownButton<String>));

Future<void> _showPicker(WidgetTester tester, SchemePicker picker) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 174, child: picker)),
        ),
      ),
    );
