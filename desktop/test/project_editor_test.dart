import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomecode_desktop/project_editor.dart';

void main() {
  late Directory root;
  late File file;
  late ProjectEditorController editor;

  setUp(() {
    root = Directory.systemTemp.createTempSync('pome-editor-test-');
    file = File('${root.path}${Platform.pathSeparator}Source.swift');
    editor = ProjectEditorController();
  });

  tearDown(() {
    editor.dispose();
    if (file.existsSync()) file.deleteSync();
    root.deleteSync();
  });

  test('rejects diagnostics outside the project root', () async {
    for (final path in [
      '../Source.swift',
      'C:/Source.swift',
      '/Source.swift',
    ]) {
      await expectLater(
        editor.open(root.path, path),
        throwsA(isA<ProjectEditorException>()),
      );
    }
    expect(editor.selectedPath, isNull);
  });

  test('clearing a workspace invalidates a pending file open', () async {
    file.writeAsStringSync('let message = "open"');
    final opening = editor.open(root.path, 'Source.swift');
    editor.clear();
    expect(await opening, ProjectOpenResult.superseded);
    expect(editor.selectedPath, isNull);
  });

  testWidgets('title tab shares one hover surface without a path popup', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: EditorTitleTab(
              title: 'Source.swift',
              filePath: 'Folder/Source.swift',
              icon: Icons.code_rounded,
              selected: true,
              onSelect: () {},
              closeLabel: 'Close file',
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    final tab = find.byType(EditorTitleTab);
    final surface = find
        .descendant(of: tab, matching: find.byType(Material))
        .first;
    final idle = tester.widget<Material>(surface).color;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(500, 200));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Source.swift')));
    await tester.pumpAndSettle();
    final hovered = tester.widget<Material>(surface).color;
    expect(hovered, isNot(idle));

    final close = find.descendant(of: tab, matching: find.byType(IconButton));
    await mouse.moveTo(tester.getCenter(close));
    await tester.pumpAndSettle();
    expect(tester.widget<Material>(surface).color, hovered);
    expect(
      tester.widget<IconButton>(close).style?.overlayColor?.resolve({
        WidgetState.hovered,
      }),
      Colors.transparent,
    );
    expect(
      tester.widget<TextButton>(find.byType(TextButton)).style?.side?.resolve({
        WidgetState.focused,
      }),
      isNot(BorderSide.none),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Folder/Source.swift'), findsNothing);
    expect(find.text('Close file'), findsNothing);
    await mouse.moveTo(const Offset(500, 200));
    await tester.pumpAndSettle();
    expect(tester.widget<Material>(surface).color, idle);
  });

  testWidgets(
    'drag tabs without switching files and close from the context menu',
    (tester) async {
      file.writeAsStringSync('let a = 1');
      final other = File('${root.path}${Platform.pathSeparator}Other.swift');
      other.writeAsStringSync('let b = 2');
      await _showEditor(tester, editor);
      await tester.runAsync(() async {
        await editor.open(root.path, 'Source.swift');
        await editor.open(root.path, 'Other.swift');
      });
      other.deleteSync();
      await tester.pumpAndSettle();
      final sourceTab = find.byKey(const ValueKey('Source.swift'));
      final otherTab = find.byKey(const ValueKey('Other.swift'));
      expect(
        tester.getCenter(sourceTab).dx,
        lessThan(tester.getCenter(otherTab).dx),
      );
      await tester.drag(
        sourceTab,
        tester.getCenter(otherTab) - tester.getCenter(sourceTab),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(sourceTab).dx,
        greaterThan(tester.getCenter(otherTab).dx),
      );
      expect(editor.selectedPath, 'Other.swift');
      await tester.tap(sourceTab, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.text('Copy relative path'), findsOneWidget);
      await tester.tap(find.text('Close file'));
      await tester.pumpAndSettle();
      expect(sourceTab, findsNothing);
      expect(editor.selectedPath, 'Other.swift');
    },
  );

  testWidgets('jumps to the diagnostic and saves UTF-8 BOM and CRLF', (
    tester,
  ) async {
    const bom = [0xef, 0xbb, 0xbf];
    const prefix = 'café 🥭 ';
    final source = '${'// editor line\r\n' * 80}${prefix}let value = 42\r\n';
    file.writeAsBytesSync([...bom, ...utf8.encode(source)]);
    await _showEditor(tester, editor);
    await tester.runAsync(() async {
      expect(
        await editor.open(
          root.path,
          'Source.swift',
          line: 81,
          column: utf8.encode(prefix).length + 1,
        ),
        ProjectOpenResult.opened,
      );
    });
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(
      field.controller!.selection.extentOffset,
      source.indexOf('let value'),
    );
    expect(field.focusNode!.hasFocus, isTrue);
    expect(field.scrollController!.offset, greaterThan(0));
    await tester.enterText(
      find.byType(TextField),
      'let số = 43\nlet tên = "☕"\n',
    );
    expect(editor.isDirty('Source.swift'), isTrue);
    await tester.runAsync(editor.saveAll);
    expect(file.readAsBytesSync(), [
      ...bom,
      ...utf8.encode('let số = 43\r\nlet tên = "☕"\r\n'),
    ]);
    expect(editor.hasUnsavedChanges, isFalse);
  });

  testWidgets('preserves external edits and skips stale diagnostic jumps', (
    tester,
  ) async {
    file.writeAsStringSync('first line\nsecond line\n');
    await _showEditor(tester, editor);
    await tester.runAsync(
      () => editor.open(root.path, 'Source.swift', line: 1),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'unsaved buffer\nnew line\n',
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    final selection = field.controller!.selection;
    file.writeAsStringSync('saved externally\n');
    await tester.runAsync(() async {
      expect(
        await editor.open(
          root.path,
          'Source.swift',
          line: 2,
          snapshotStartedAt: DateTime.now().add(const Duration(seconds: 1)),
        ),
        ProjectOpenResult.stale,
      );
      await expectLater(
        editor.saveAll(),
        throwsA(isA<ProjectEditorException>()),
      );
    });
    expect(field.controller!.selection, selection);
    expect(field.controller!.text, 'unsaved buffer\nnew line\n');
    expect(file.readAsStringSync(), 'saved externally\n');
    expect(editor.hasUnsavedChanges, isTrue);
  });
}

Future<void> _showEditor(WidgetTester tester, ProjectEditorController editor) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ProjectEditor(controller: editor)),
      ),
    );
