import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomecode_desktop/project_dependencies.dart';

void main() {
  late Directory project;

  setUp(() async {
    project = await Directory.systemTemp.createTemp('pome-dependencies-');
  });

  tearDown(() async {
    await project.delete(recursive: true);
  });

  Future<void> write(String relative, String content) async {
    final file = File('${project.path}/$relative');
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
  }

  DependencyLockfile lock(
    List<DependencyLockfile> locks,
    DependencyManager manager,
  ) => locks.singleWhere((value) => value.manager == manager);

  List<(String, String)> versions(DependencyLockfile lock) => [
    for (final dependency in lock.dependencies)
      (dependency.name, dependency.version),
  ];

  const resolvedState = {'version': '1.2.3', 'revision': 'pinned-release'};
  String swiftPackage(String name, {int schema = 3}) {
    if (schema == 1) {
      return jsonEncode({
        'version': schema,
        'object': {
          'pins': [
            {'package': name, 'state': resolvedState},
          ],
        },
      });
    }
    return jsonEncode({
      'version': schema,
      'pins': [
        {'identity': name, 'state': resolvedState},
      ],
    });
  }

  test(
    'reads Flutter lockfiles with exact versions and iOS precedence',
    () async {
      await write('Podfile.lock', 'PODS: [OtherPod (6.5.4)]\n');
      await write('ios/Podfile.lock', '''
PODS:
  - LocalPod/Core (1.2.3)
  - RootPod (2.3.4):
    - LocalPod/Core (~> 1.0)
DEPENDENCIES:
  - RootPod (~> 2.0)
''');
      await write('pubspec.yaml', 'dependencies: {foo: ^1.0.0}\n');
      await write('pubspec.lock', '''
packages:
  foo:
    description: {name: foo}
    source: hosted
    version: "1.0.4"
''');
      const workspace =
          'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved';
      await write(workspace, swiftPackage('runner-dependency', schema: 2));
      await write('Package.resolved', swiftPackage('unrelated-root-package'));

      final locks = await readProjectDependencies(project.path, flutter: true);
      final pods = lock(locks, DependencyManager.cocoaPods);
      expect(pods.path, 'ios/Podfile.lock');
      expect(versions(pods), [
        ('LocalPod/Core', '1.2.3'),
        ('RootPod', '2.3.4'),
      ]);

      final pub = lock(locks, DependencyManager.flutterPub);
      expect(pub.path, 'pubspec.lock');
      expect(versions(pub), [('foo', '1.0.4')]);

      final swift = lock(locks, DependencyManager.swiftPackageManager);
      expect(swift.path, workspace);
      expect(versions(swift), [('runner-dependency', '1.2.3')]);
    },
  );

  test('prefers the explicitly selected nested native project', () async {
    await write('Podfile.lock', 'PODS: [OtherPod (4.5.6)]\n');
    await write('Clients/My App/Podfile.lock', 'PODS: [LocalPod (1.2.3)]\n');
    const selected =
        'Clients/My App/Main.xcodeproj/'
        'project.xcworkspace/xcshareddata/swiftpm/Package.resolved';
    await write(selected, swiftPackage('MainPin', schema: 1));
    await write(
      'Clients/My App/Main.xcworkspace/xcshareddata/swiftpm/Package.resolved',
      swiftPackage('sibling-pin'),
    );

    final locks = await readProjectDependencies(
      project.path,
      xcodeTarget: r'Clients\My App\Main.xcodeproj',
    );
    expect(
      lock(locks, DependencyManager.cocoaPods).path,
      'Clients/My App/Podfile.lock',
    );
    final swift = lock(locks, DependencyManager.swiftPackageManager);
    expect(swift.path, selected);
    expect(versions(swift), [('MainPin', '1.2.3')]);
    expect(
      lock(locks, DependencyManager.flutterPub).status,
      LockfileStatus.missing,
    );
  });

  test('uses custom iOS containers when Flutter Runner has no lock', () async {
    const app = 'ios/Custom.xcworkspace/xcshareddata/swiftpm/Package.resolved';
    await write(app, '''
{
  "version": 3,
  "pins": [
    {"identity": "branch-pin", "state": {"branch": "main", "revision": "1234567890"}},
    {"identity": "revision-pin", "state": {"revision": "abcdef1234"}}
  ]
}
''');
    await write('Package.resolved', swiftPackage('unrelated-root-package'));

    final locks = await readProjectDependencies(project.path, flutter: true);
    final swift = lock(locks, DependencyManager.swiftPackageManager);
    expect(swift.path, app);
    expect(versions(swift), [
      ('branch-pin', 'main @ 1234567890'),
      ('revision-pin', 'abcdef1234'),
    ]);
  });

  test('lists independent Xcode locks with their origins', () async {
    const workspace = 'First.xcworkspace/xcshareddata/swiftpm/Package.resolved';
    const xcodeProject =
        'Second.xcodeproj/project.xcworkspace/'
        'xcshareddata/swiftpm/Package.resolved';
    await write(xcodeProject, swiftPackage('second', schema: 2));
    await write(workspace, swiftPackage('first'));
    await write('ios/Pods/$workspace', swiftPackage('generated'));

    final locks = await readProjectDependencies(project.path);
    final swift = locks.where(
      (item) => item.manager == DependencyManager.swiftPackageManager,
    );
    expect(swift.map((item) => item.path), [workspace, xcodeProject]);
    expect(swift.map(versions), [
      [('first', '1.2.3')],
      [('second', '1.2.3')],
    ]);
  });

  test('distinguishes missing, malformed, and valid empty locks', () async {
    await write('Podfile.lock', 'COCOAPODS: 1.16.2\n');
    await write('Package.resolved', '{"version": 3, "pins": ');
    await write('pubspec.yaml', 'dependencies: {foo: ^1.0.0}\n');

    final locks = await readProjectDependencies(project.path);
    final pods = lock(locks, DependencyManager.cocoaPods);
    expect(pods.status, LockfileStatus.ready);
    expect(pods.dependencies, isEmpty);
    final pub = lock(locks, DependencyManager.flutterPub);
    expect(pub.status, LockfileStatus.missing);
    expect(pub.path, isNull);
    final swift = lock(locks, DependencyManager.swiftPackageManager);
    expect(swift.status, LockfileStatus.unreadable);
    expect(swift.path, 'Package.resolved');
  });

  test(
    'rejects an oversized lock without failing the other managers',
    () async {
      await write('pubspec.lock', ' ' * (2 * 1024 * 1024 + 1));
      await write('Podfile.lock', 'PODS: []\n');

      final locks = await readProjectDependencies(project.path);
      expect(
        lock(locks, DependencyManager.cocoaPods).status,
        LockfileStatus.ready,
      );
      expect(
        lock(locks, DependencyManager.flutterPub).status,
        LockfileStatus.unreadable,
      );
    },
  );
}
