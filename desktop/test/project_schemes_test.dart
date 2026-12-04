import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomecode_desktop/project_schemes.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('pome-shared-schemes-');
  });

  tearDown(() => root.deleteSync(recursive: true));

  void write(String relative, [String text = '']) {
    final separator = Platform.pathSeparator;
    final file = File(
      '${root.path}$separator${relative.replaceAll('/', separator)}',
    );
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(text);
  }

  void scheme(String container, String name, [String text = '']) {
    write('$container/xcshareddata/xcschemes/$name.xcscheme', text);
  }

  test(
    'lists only the selected project shared schemes in stable order',
    () async {
      scheme('Apps/Local.xcodeproj', '测试 & Prod');
      scheme('Apps/Local.xcodeproj', 'Development');
      scheme('Other.xcodeproj', 'Unrelated');
      write(
        'Apps/Local.xcodeproj/xcuserdata/User.xcuserdatad/xcschemes/Private.xcscheme',
      );
      write('Apps/Local.xcodeproj/xcshareddata/xcschemes/README.txt');

      expect(
        await readSharedSchemes(
          root.path,
          xcodeTarget: 'Apps\\Local.xcodeproj',
          flutter: false,
        ),
        ['Development', '测试 & Prod'],
      );
      expect(await readSharedSchemes(root.path, flutter: false), isEmpty);
      expect(
        await readSharedSchemes(
          root.path,
          xcodeTarget: '../Local.xcodeproj',
          flutter: false,
        ),
        isEmpty,
      );
    },
  );

  test(
    'follows workspace group and container references inside the root',
    () async {
      const workspace = 'Apps/Team/Products.xcworkspace';
      write('$workspace/contents.xcworkspacedata', '''
<?xml version="1.0" encoding="UTF-8"?>
<Workspace version="1.0">
  <Group name="Group" location="group:Shared &amp; Core">
    <Group name="Nested" location="group:Nested">
      <FileRef location="group:Hello.xcodeproj" />
      <FileRef location="container:../Sibling.xcodeproj" />
      <FileRef location="group:../../../../../Escape.xcodeproj" />
    </Group>
    <Group name="Reset" location="container:Other">
      <FileRef location="group:Reset.xcodeproj" />
    </Group>
  </Group>
  <FileRef location="absolute:/tmp/Outside.xcodeproj" />
</Workspace>
''');
      scheme(workspace, 'Workspace');
      scheme('Apps/Team/Shared & Core/Nested/Hello.xcodeproj', 'Shared');
      scheme('Apps/Sibling.xcodeproj', 'Shared');
      scheme('Apps/Sibling.xcodeproj', 'Sibling');
      scheme('Apps/Team/Other/Reset.xcodeproj', 'Reset');
      scheme('Apps/Team/Products.xcodeproj', 'Not referenced');
      scheme('Unrelated.xcodeproj', 'Not in the workspace');

      expect(
        await readSharedSchemes(
          root.path,
          xcodeTarget: workspace,
          flutter: false,
        ),
        ['Reset', 'Shared', 'Sibling', 'Workspace'],
      );
    },
  );

  test(
    'uses the matching project if a generated workspace is absent',
    () async {
      const workspace = 'Apps/App.xcworkspace';
      scheme('Apps/App.xcodeproj', 'App Dev');
      scheme('Apps/Other.xcodeproj', 'Other');

      expect(
        await readSharedSchemes(
          root.path,
          xcodeTarget: workspace,
          flutter: false,
        ),
        ['App Dev'],
      );
      write('$workspace/contents.xcworkspacedata', '<Workspace>');
      expect(
        await readSharedSchemes(
          root.path,
          xcodeTarget: workspace,
          flutter: false,
        ),
        isEmpty,
      );
    },
  );

  test(
    'offers only Flutter iOS app flavors with a matching Debug configuration',
    () async {
      const project = 'ios/Runner.xcodeproj';
      const workspace = 'ios/Runner.xcworkspace';
      write('$workspace/contents.xcworkspacedata', '''
<Workspace><FileRef location="group:Runner.xcodeproj" /></Workspace>
''');
      scheme(project, 'Runner', _runnable('Debug-Runner'));
      scheme(project, 'staging', _runnable('Debug-staging'));
      scheme(project, 'releaseOnly', _runnable('Release-releaseOnly'));
      scheme(
        project,
        'testHelper',
        _runnable('Debug-testHelper', product: 'RunnerTests.xctest'),
      );
      scheme(
        project,
        'differentConfiguration',
        _runnable('Debug-somethingElse'),
      );
      scheme(project, 'broken', '<Scheme>');
      scheme(workspace, 'QA', _runnable('Debug-qa'));
      scheme('macos/Runner.xcodeproj', 'desktop', _runnable('Debug-desktop'));
      scheme(
        'ios/NotReferenced.xcodeproj',
        'unrelated',
        _runnable('Debug-unrelated'),
      );

      expect(await readSharedSchemes(root.path, flutter: true), [
        'QA',
        'staging',
      ]);
    },
  );
}

String _runnable(String configuration, {String product = 'Runner.app'}) =>
    '''
<Scheme>
  <LaunchAction buildConfiguration="$configuration">
    <BuildableProductRunnable>
      <BuildableReference BuildableName="$product" />
    </BuildableProductRunnable>
  </LaunchAction>
</Scheme>
''';
