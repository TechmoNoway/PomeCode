import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/appearance.dart';
import 'package:pomecode_desktop/build_console.dart';
import 'package:pomecode_desktop/git_clone_dialog.dart';
import 'package:pomecode_desktop/project_launcher.dart';

void main() {
  testWidgets('opens the clone form and suggests a folder without cloning', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(780, 428);
    addTearDown(tester.view.reset);
    final messages = tester.binding.defaultBinaryMessenger;
    const destination = r'C:\Projects';
    messages.setMockMethodCallHandler(filePickerChannel, (call) async {
      expect(call.method, 'choose');
      return destination;
    });
    addTearDown(
      () => messages.setMockMethodCallHandler(filePickerChannel, null),
    );

    var closed = false;
    String? result;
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
          home: Builder(
            builder: (context) => Scaffold(
              body: ProjectLauncher(
                recent: const [],
                loadingRecents: false,
                busy: false,
                onBrowse: () {},
                onClone: () async {
                  result = await showGitCloneDialog(context);
                  closed = true;
                },
                onOpenPath: (_) {},
                onOpenRecent: (_) {},
                onRemoveRecent: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Clone Git Repository…'));
    await tester.pumpAndSettle();
    expect(find.text('Clone Git Repository'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Clone'))
          .onPressed,
      isNull,
    );

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'https://example.com/org/Bản thử.git');
    await tester.pump();
    expect(tester.widget<TextField>(fields.at(2)).controller?.text, 'Bản thử');
    await tester.tap(find.text('Browse…'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(fields.at(1)).controller?.text,
      destination,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Clone'))
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
    expect(tester.takeException(), isNull);
  });
}
