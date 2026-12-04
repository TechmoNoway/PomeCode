import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomecode_desktop/recent_projects.dart';

void main() {
  late Directory folder;
  late File history;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('pome-recent-');
    history = File('${folder.path}/profile/recent-projects.json');
  });

  tearDown(() async {
    await folder.delete(recursive: true);
  });

  List<String> paths(List<RecentProject> projects) => [
    for (final project in projects) project.path,
  ];

  test('reading or removing an empty history creates no file', () async {
    final store = RecentProjectsStore(history);
    expect(await store.load(), isEmpty);
    expect(await store.remove(r'C:\Projects\Missing'), isEmpty);
    expect(await history.parent.exists(), isFalse);
  });

  test('moves reopened projects to the front and updates their mode', () async {
    const native = RecentProject(path: r'C:\Projects\Demo App', flutter: false);
    const flutter = RecentProject(path: 'c:/projects/Demo App/', flutter: true);
    const other = RecentProject(
      path: r'C:\Projects\Un autre choix',
      flutter: false,
    );
    final store = RecentProjectsStore(history);

    await store.remember(native);
    await store.remember(other);
    final updated = await store.remember(flutter);
    expect(paths(updated), [flutter.path, other.path]);
    expect(updated.first.name, 'Demo App');
    expect(updated.first.flutter, isTrue);
    expect(paths(await RecentProjectsStore(history).load()), paths(updated));

    final afterRemoval = await store.remove(r'C:\PROJECTS\DEMO APP');
    expect(paths(afterRemoval), [other.path]);
  });

  test('bounds the history to ten projects per store', () async {
    final store = RecentProjectsStore();
    final untouched = RecentProjectsStore();
    for (var sequence = 0; sequence < 12; sequence++) {
      await store.remember(
        RecentProject(path: 'C:/Projects/App $sequence', flutter: true),
      );
    }
    expect(paths(await store.load()), [
      for (var sequence = 11; sequence >= 2; sequence--)
        'C:/Projects/App $sequence',
    ]);
    expect(await untouched.load(), isEmpty);
  });

  test(
    'ignores corrupt history and preserves valid rows of mixed JSON',
    () async {
      await history.parent.create(recursive: true);
      await history.writeAsString('[{"path":');
      final store = RecentProjectsStore(history);
      expect(await store.load(), isEmpty);
      await history.writeAsBytes([0xff]);
      expect(await store.load(), isEmpty);

      await history.writeAsString(
        jsonEncode([
          'not a project',
          {'path': 'C:/Projects/Alpha', 'flutter': false},
          {'path': 42, 'flutter': false},
          {'path': 'C:/Projects/Bravo', 'flutter': true},
          {'path': 'c:/projects/alpha', 'flutter': true},
          {'path': 'C:/Projects/No Mode'},
          {'path': ' ', 'flutter': false},
        ]),
      );
      final updated = await store.remember(
        const RecentProject(path: 'C:/Projects/Charlie', flutter: false),
      );
      expect(paths(updated), [
        'C:/Projects/Charlie',
        'C:/Projects/Alpha',
        'C:/Projects/Bravo',
      ]);
      expect(updated[1].flutter, isFalse);
    },
  );

  test('serializes mutating multiple stores of the same history', () async {
    final first = RecentProjectsStore(history);
    final second = RecentProjectsStore(history);
    const alpha = RecentProject(path: 'C:/Projects/Alpha', flutter: false);
    const bravo = RecentProject(path: 'C:/Projects/Bravo', flutter: false);
    const charlie = RecentProject(path: 'C:/Projects/Charlie', flutter: true);

    await Future.wait([
      first.remember(alpha),
      second.remember(bravo),
      first.remove(alpha.path),
      second.remember(charlie),
    ]);

    expect(paths(await first.load()), [charlie.path, bravo.path]);
    expect(await history.parent.list().length, 1);
  });

  test(
    'reports storage failures and still processes later mutations',
    () async {
      final obstruction = File(history.parent.path);
      await obstruction.writeAsString('Not a directory');
      final store = RecentProjectsStore(history);
      const project = RecentProject(
        path: 'C:/Projects/Recover',
        flutter: false,
      );

      await expectLater(
        store.remember(project),
        throwsA(isA<FileSystemException>()),
      );
      await obstruction.delete();
      expect(paths(await store.remember(project)), [project.path]);
    },
  );
}
