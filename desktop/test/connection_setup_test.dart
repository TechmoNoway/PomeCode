import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/appearance.dart';
import 'package:pomecode_desktop/connection_setup.dart';
import 'package:pomecode_desktop/language.dart';
import 'package:pomecode_desktop/setup_progress.dart';
import 'package:pomecode_desktop/setup_wizard.dart';

class FakeConnection extends SetupConnectionApi {
  List<ReimsVM> machines = [(name: 'Local', state: 'running', port: 2222)];
  Map<String, dynamic> saved = {'flutter': '/dev/flutter'};
  final calls = <String>[];
  bool fail = false;
  bool signIn = true;
  bool hasPassword = false;

  @override
  Future<Map<String, dynamic>> profile() async => saved;

  @override
  Future<void> save(Map<String, dynamic> value) async {
    calls.add('save');
    saved = value;
  }

  @override
  Future<List<ReimsVM>> discover() async => machines;

  @override
  Future<void> console(String vm) async {
    calls.add('console $vm');
    machines = [(name: vm, state: 'running', port: 2222)];
  }

  @override
  Future<Map<String, dynamic>> request(
    String action,
    Map<String, dynamic> target, {
    String? password,
  }) async {
    calls.add(action);
    if (action == 'inspect') {
      return {'fingerprint': 'SHA256:fixture', 'hasPassword': hasPassword};
    }
    if (action == 'connect' && password != 'test-password') {
      throw StateError('missing password');
    }
    if (fail) {
      throw const SetupFailure('The selected VM does not own this SSH port.');
    }
    return {'signedIn': signIn};
  }
}

class FakeInstaller extends FakeConnection {
  bool failConsole = false;
  Completer<void>? pending;

  @override
  Future<void> createVM(String name, String macOS, int disk) async {
    calls.add('create $name $macOS $disk');
    await pending?.future;
    if (this.fail) {
      throw const SetupFailure('No free local SSH port was found.');
    }
    machines.add((name: name, state: 'stopped', port: 2223));
  }

  @override
  Future<void> console(String vm) async {
    calls.add('console $vm');
    if (failConsole) throw const FormatException();
    machines.removeWhere((v) => v.name == vm);
    machines.add((name: vm, state: 'running', port: 2223));
  }

  @override
  Future<void> eject(String vm) async => calls.add('eject $vm');
}

SetupStore newInstall() => SetupStore(
  progress: const SetupProgress(
    step: SetupStep.nextSteps,
    path: SetupPath.create,
  ),
);

Widget connectionApp(
  FakeConnection api, {
  bool vi = false,
  SetupStore? store,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: workspaceTheme(Brightness.light),
  locale: Locale(vi ? 'vi' : 'en'),
  supportedLocales: supportedLanguages,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(
    body: SetupWizard(
      store:
          store ??
          SetupStore(
            progress: const SetupProgress(
              step: SetupStep.nextSteps,
              path: SetupPath.existing,
            ),
          ),
      onExit: () {},
      connectionApi: api,
    ),
  ),
);

void main() {
  Future<void> press(WidgetTester tester, String label) async {
    final finder = find.text(label).last;
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> launch(
    WidgetTester tester,
    FakeConnection api, {
    bool vi = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(762, 474);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(connectionApp(api, vi: vi));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'create VM once, resume after a failed start, then eject only after sign in',
    (t) async {
      final api = FakeInstaller()..failConsole = true;
      final store = newInstall();
      await t.pumpWidget(connectionApp(api, store: store));
      await t.pumpAndSettle();
      await press(t, 'Create VM and start');
      expect(api.calls, [
        'create pome-macos sequoia 128',
        'console pome-macos',
      ]);
      expect(store.progress.createdVM, 'pome-macos');
      expect(api.saved.keys, isNot(contains('vm')));
      expect(find.textContaining('VM created.'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      api.failConsole = false;
      await t.pumpWidget(
        connectionApp(
          api,
          store: SetupStore(
            progress: SetupProgress.parse(store.progress.toJson()),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Finish installing macOS'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField).last).controller!.text,
        '2223',
      );
      expect(find.text('Eject installer'), findsNothing);
      await press(t, 'Open macOS Console');
      await t.enterText(find.byType(TextField).first, 'dev');
      api.signIn = false;
      await press(t, 'Check & save');
      expect(find.text('Eject installer'), findsNothing);
      api.signIn = true;
      await press(t, 'Check & save');
      expect(api.saved['vm'], 'pome-macos');
      await press(t, 'Eject installer');
      expect(api.calls.last, 'eject pome-macos');
      expect(find.text('Eject installer'), findsNothing);
      expect(api.calls.where((c) => c.startsWith('create ')), hasLength(1));
    },
  );

  testWidgets('new install does not fall back to another VM on resume', (
    t,
  ) async {
    final api = FakeInstaller();
    await t.pumpWidget(
      connectionApp(
        api,
        store: SetupStore(
          progress: const SetupProgress(
            step: SetupStep.nextSteps,
            path: SetupPath.create,
            createdVM: 'missing',
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('new VM was not found'), findsOneWidget);
    expect(find.text('Open macOS Console'), findsNothing);
    await press(t, 'Set up another VM');
    await press(t, 'Use an existing VM');
    expect(find.text('Connect your macOS VM'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets(
    'Vietnamese setup preserves choices on resize and handles failures',
    (t) async {
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      t.view.physicalSize = const Size(762, 474);
      final api = FakeInstaller()..fail = true;
      await t.pumpWidget(connectionApp(api, store: newInstall(), vi: true));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '../bad');
      await press(t, 'Tạo và khởi động máy ảo');
      expect(api.calls, isEmpty);
      await t.enterText(find.byType(TextField), 'my-vm');
      await press(t, 'Sequoia 15');
      await press(t, 'Tahoe 26');
      await press(t, '128 GB');
      await press(t, '256 GB');
      for (final size in [const Size(360, 800), const Size(1366, 768)]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          'my-vm',
        );
      }
      await press(t, 'Tạo và khởi động máy ảo');
      expect(api.calls, ['create my-vm tahoe 256']);
      expect(find.textContaining('Không tìm thấy cổng SSH'), findsOneWidget);
      api.fail = false;
      api.pending = Completer<void>();
      await t.tap(find.text('Tạo và khởi động máy ảo'));
      await t.pump();
      expect(find.textContaining('Đang chuẩn bị bộ phục hồi'), findsOneWidget);
      expect(find.text('Tạo và khởi động máy ảo'), findsNothing);
      api.pending!.complete();
      await t.pumpAndSettle();
      expect(api.calls.last, 'console my-vm');
      expect(find.text('Hoàn tất cài đặt macOS'), findsOneWidget);
    },
  );

  testWidgets(
    'console checks saved target automatically without overwriting its profile',
    (t) async {
      final api = FakeConnection()
        ..machines = [(name: 'Local', state: 'stopped', port: 2222)]
        ..saved = {
          'vm': 'Local',
          'ssh': 'dev@127.0.0.1',
          'port': 2222,
          'sshConfig': 'none',
        };
      await launch(t, api);
      await press(t, 'Open macOS Console');
      expect(api.calls, ['console Local', 'check']);
      expect(find.textContaining('desktop is ready'), findsOneWidget);
      expect(find.text('Account & login'), findsOneWidget);
    },
  );

  testWidgets(
    'using a saved password still requires fingerprint confirmation',
    (t) async {
      final api = FakeConnection()..hasPassword = true;
      await launch(t, api);
      await t.enterText(find.byType(TextField).first, 'pome');
      await press(t, 'Pair SSH');
      expect(find.text('Use the saved password for this VM'), findsOneWidget);
      expect(find.text('macOS password'), findsNothing);
      expect(api.calls, ['inspect']);
      await press(t, 'The fingerprints match.');
      await press(t, 'Pair & save');
      expect(api.calls, ['inspect', 'connectSaved', 'save']);
      expect(api.saved.keys, isNot(contains('password')));
    },
  );

  testWidgets(
    'starts selected VM, checks input and saves only after authentication',
    (t) async {
      final api = FakeConnection()
        ..machines = [(name: 'Local', state: 'stopped', port: 2222)];
      await launch(t, api);
      expect(
        t.widget<TextField>(find.byType(TextField).last).controller!.text,
        '2222',
      );
      await press(t, 'Open macOS Console');
      await press(t, 'Check & save');
      expect(api.calls, ['console Local']);
      await t.enterText(find.byType(TextField).first, 'dev');
      api.fail = true;
      await press(t, 'Check & save');
      expect(api.calls, ['console Local', 'check']);
      expect(find.textContaining('does not own'), findsOneWidget);
      api.fail = false;
      api.signIn = false;
      await press(t, 'Check & save');
      expect(api.saved['vm'], 'Local');
      expect(api.saved['flutter'], '/dev/flutter');
      expect(api.saved['ssh'], 'dev@127.0.0.1');
      expect(
        find.textContaining('Open the console and sign in'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'pin confirmation, cancellation, pairing and removing the local key',
    (t) async {
      final api = FakeConnection();
      await launch(t, api);
      await t.enterText(find.byType(TextField).first, 'dev');
      await press(t, 'Pair SSH');
      expect(find.text('SHA256:fixture'), findsOneWidget);
      expect(t.widget<TextField>(find.byType(TextField).last).enabled, isFalse);
      await press(t, 'Cancel');
      expect(api.calls, ['inspect']);
      await press(t, 'Pair SSH');
      await press(t, 'The fingerprints match.');
      final password = find.byType(TextField).last;
      expect(t.widget<TextField>(password).obscureText, isTrue);
      await t.enterText(password, 'test-password');
      await press(t, 'Pair & save');
      expect(api.calls, ['inspect', 'inspect', 'connect', 'save']);
      expect(api.saved['pairFingerprint'], 'SHA256:fixture');
      expect(api.saved.toString(), isNot(contains('test-password')));
      await press(t, 'Forget key');
      await press(t, 'Cancel');
      expect(api.calls, isNot(contains('forget')));
      await press(t, 'Forget key');
      await press(t, 'Forget key');
      expect(api.saved.containsKey('pairFingerprint'), isFalse);
      expect(api.calls, contains('forget'));
    },
  );
  testWidgets('empty and multiple VMs with Vietnamese text and small window', (
    t,
  ) async {
    final api = FakeConnection()..machines = [];
    await launch(t, api, vi: true);
    expect(find.textContaining('Chưa có máy ảo'), findsOneWidget);
    api.machines = [
      (name: 'VM 1', state: 'running', port: 2222),
      (name: 'VM 2', state: 'running', port: 2223),
    ];
    await press(t, 'Tải lại danh sách');
    expect(find.text('2222'), findsNothing);
    await t.tap(find.byType(DropdownButtonFormField<ReimsVM>));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('VM 2').last);
    await t.pumpAndSettle();
    expect(find.text('2223'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'developer');
    t.view.physicalSize = const Size(360, 800);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    await press(t, 'Ghép nối SSH');
    expect(find.text('Xác minh máy ảo macOS'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
