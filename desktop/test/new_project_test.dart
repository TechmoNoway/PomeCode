import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomecode_desktop/new_project.dart';
import 'package:pomecode_desktop/project_files.dart';
import 'package:pomecode_desktop/storyboard.dart';
import 'package:xml/xml.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('storyboard controls retain their text and frames after saving XML', () {
    final model = StoryboardModel(
      File('assets/templates/Main.storyboard').readAsStringSync(),
    );
    final id = model.add('button', model.scenes.first);
    final button = model.byId(id)!;
    model.setCaption(button, 'Start');
    model.move(button, const Offset(18, 90));
    final reopened = StoryboardModel(model.xml.toXmlString());
    expect(reopened.caption(reopened.byId(id)!), 'Start');
    expect(reopened.frame(reopened.byId(id)!).topLeft, const Offset(18, 90));
    expect(reopened.xml.findAllElements('viewLayoutGuide').length, 1);
  });
  test('creates shared native app targets without replacing existing projects', () async {
    final parent = await Directory.systemTemp.createTemp('pome-template-test-');
    addTearDown(() => parent.delete(recursive: true));
    for (final interface in ['SwiftUI', 'Storyboard']) {
      final name = 'Test$interface';
      final options = (
        name: name,
        organization: 'dev.pome',
        interface: interface,
      );
      final root = await createAppProject(parent.path, options);
      final target = File('$root/$name.xcodeproj/project.pbxproj');
      expect(await target.readAsString(), contains('dev.pome.$name'));
      final entry = File(
        '$root/$name/${interface == "SwiftUI" ? "ContentView.swift" : "Main.storyboard"}',
      );
      expect(await entry.exists(), isTrue);
      expect(
        File('$root/$name.xcodeproj/xcshareddata/xcschemes/$name.xcscheme')
            .existsSync(),
        isTrue,
      );
      await expectLater(
        createAppProject(parent.path, options),
        throwsA(isA<ProjectEditorException>()),
      );
    }
  });
}
