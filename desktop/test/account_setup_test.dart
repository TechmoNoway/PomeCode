import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/account_setup.dart';
import 'package:pomecode_desktop/appearance.dart';
import 'package:pomecode_desktop/language.dart';

Widget accountApp(AccountRequest request, {bool vi = false}) => MaterialApp(
  theme: workspaceTheme(Brightness.dark),
  debugShowCheckedModeBanner: false,
  locale: Locale(vi ? 'vi' : 'en'),
  supportedLocales: supportedLanguages,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(
    body: AccountSetup(
      profile: const {'vm': 'Test', 'ssh': 'dev@127.0.0.1'},
      request: request,
    ),
  ),
);

void main() {
  Future<void> press(WidgetTester t, String label) async {
    final f = find.text(label).last;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  test('generated passwords use mixed character groups', () {
    final passwords = List.generate(32, (_) => generateAccountPassword());
    expect(passwords.toSet().length, 32);
    for (final p in passwords) {
      expect(p.length, 20);
      for (final group in ['[a-z]', '[A-Z]', '[0-9]', '[^a-zA-Z0-9]']) {
        expect(p, matches(RegExp(group)));
      }
    }
  });

  testWidgets('new account asks for opt-in and reports a partial result', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(762, 474);
    addTearDown(t.view.reset);
    final calls = <Map<String, dynamic>>[];
    await t.pumpWidget(
      accountApp((input) async {
        calls.add(input);
        return input['action'] == 'status'
            ? {
                'signedIn': true,
                'admin': true,
                'fileVault': 'off',
                'automatic': true,
              }
            : {'created': true, 'saved': false, 'loginSet': false};
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('Turn off automatic login'), findsOneWidget);
    await press(t, 'Create standard account');
    expect(
      t.widget<TextField>(find.byType(TextField).last).obscureText,
      isTrue,
    );
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(calls.length, 1);
    await press(t, 'Save the new password in Windows Credential Manager');
    await press(t, 'Automatically sign in to this account on startup');
    await press(
      t,
      'I have a copy of the password and want to create this account.',
    );
    await press(t, 'Create standard account');
    expect(calls.last['name'], 'pome');
    expect(calls.last['save'], true);
    expect(calls.last['automatic'], true);
    expect(calls.last['password'].length, 20);
    expect(find.textContaining('Could not save this password'), findsOneWidget);
    expect(
      find.textContaining('Automatic login was not confirmed'),
      findsOneWidget,
    );
  });

  testWidgets('standard account can enable then disable with explicit action', (
    t,
  ) async {
    final actions = <String>[];
    await t.pumpWidget(
      accountApp((input) async {
        actions.add(input['action']);
        return {
          'signedIn': true,
          'admin': false,
          'fileVault': 'off',
          'automatic': input['action'] == 'enable',
        };
      }),
    );
    await t.pumpAndSettle();
    expect(find.text('Create standard account'), findsNothing);
    await press(t, 'Enable automatic login');
    await t.enterText(find.byType(TextField), 'secret');
    await press(t, 'Enable automatic login');
    await press(t, 'Turn off automatic login');
    await press(t, 'Turn off automatic login');
    expect(actions, ['status', 'enable', 'disable']);
  });

  testWidgets('FileVault disables auto login on a small Vietnamese window', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      accountApp(
        (_) async => {'signedIn': true, 'admin': false, 'fileVault': 'on'},
        vi: true,
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('FileVault'), findsOneWidget);
    expect(find.text('Bật đăng nhập tự động'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
