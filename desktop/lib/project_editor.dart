import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'project_files.dart';

export 'project_files.dart' show ProjectEditorException;

enum ProjectOpenResult { opened, stale, superseded }

const _editorFileLimit = 512 * 1024;
const _utf8Bom = [0xef, 0xbb, 0xbf];
final _nonText = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1a\x1c-\x1f]');

class _Document {
  _Document(this.root, this.relative, this.file, this.bytes, this.savedText)
    : buffer = TextEditingController(text: savedText),
      hasBom = bytes.length >= 3 && listEquals(bytes.sublist(0, 3), _utf8Bom),
      useCrLf =
          savedText.contains('\r\n') &&
          !savedText.replaceAll('\r\n', '').contains('\n');

  final String root;
  final String relative;
  final File file;
  final TextEditingController buffer;
  final bool hasBom;
  final bool useCrLf;
  List<int> bytes;
  String savedText;

  String get name => relative.split('/').last;
  bool get dirty => buffer.text != savedText;

  List<int> encode(String text) {
    final lineEndings = useCrLf
        ? text.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n')
        : text;
    return [if (hasBom) ..._utf8Bom, ...utf8.encode(lineEndings)];
  }
}

class ProjectEditorController extends ChangeNotifier {
  final _documents = <_Document>[];
  _Document? _selected;
  Future<void>? _saving;
  int _openRequest = 0;
  int _focusRequest = 0;
  bool _disposed = false;

  String? get selectedPath => _selected?.relative;
  bool get hasUnsavedChanges => _documents.any((document) => document.dirty);
  bool get isSaving => _saving != null;

  bool isDirty(String relative) => _documents.any(
    (document) =>
        document.relative == relative.replaceAll('\\', '/') && document.dirty,
  );

  Future<ProjectOpenResult> open(
    String root,
    String relative, {
    int? line,
    int? column,
    DateTime? snapshotStartedAt,
  }) async {
    final request = ++_openRequest;
    final normalized = normalizeProjectPath(relative);
    try {
      final canonicalRoot = await resolveProjectRoot(root);
      final file = File(
        await resolveProjectPath(canonicalRoot, normalized, directory: false),
      );
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) {
        throw const ProjectEditorException('Choose a project file.');
      }
      final bytes = await _readFile(file);
      final text = _decodeFile(bytes);
      if (_disposed || request != _openRequest) {
        return ProjectOpenResult.superseded;
      }

      _Document? document = _documents
          .where((entry) => entry.file.path == file.path)
          .firstOrNull;
      final stale =
          line != null &&
          snapshotStartedAt != null &&
          ((document?.dirty ?? false) ||
              stat.modified.isAfter(snapshotStartedAt));
      if (document == null ||
          (!document.dirty && !listEquals(bytes, document.bytes))) {
        final replacement = _Document(
          canonicalRoot,
          normalized,
          file,
          bytes,
          text,
        );
        replacement.buffer.addListener(_bufferChanged);
        if (document == null) {
          _documents.add(replacement);
        } else {
          _documents[_documents.indexOf(document)] = replacement;
          replacement.buffer.selection = TextSelection.collapsed(
            offset: document.buffer.selection.extentOffset.clamp(
              0,
              text.length,
            ),
          );
          document.buffer.dispose();
        }
        document = replacement;
      }

      if (line != null && !stale) {
        document.buffer.selection = TextSelection.collapsed(
          offset: _position(document.buffer.text, line, column),
        );
      }
      _select(document);
      return stale ? ProjectOpenResult.stale : ProjectOpenResult.opened;
    } on ProjectEditorException {
      if (_disposed || request != _openRequest) {
        return ProjectOpenResult.superseded;
      }
      rethrow;
    } on FileSystemException {
      if (_disposed || request != _openRequest) {
        return ProjectOpenResult.superseded;
      }
      throw const ProjectEditorException('Could not open this file.');
    }
  }

  void _select(_Document document) {
    _selected = document;
    _focusRequest++;
    notifyListeners();
  }

  void _bufferChanged() {
    if (!_disposed) notifyListeners();
  }

  void _close(_Document document) {
    final index = _documents.indexOf(document);
    if (isSaving || index < 0) return;
    _documents.removeAt(index);
    if (_selected == document) {
      _selected = _documents.isEmpty
          ? null
          : _documents[index.clamp(0, _documents.length - 1)];
      _focusRequest++;
    }
    document.buffer.dispose();
    notifyListeners();
  }

  void clear() {
    _openRequest++;
    _clearDocuments();
    notifyListeners();
  }

  void _clearDocuments() {
    _selected = null;
    for (final document in _documents) {
      document.buffer.dispose();
    }
    _documents.clear();
  }

  Future<void> saveAll() => _saveDocuments(_documents.toList());

  Future<void> _saveSelected() => _saveDocuments([?_selected]);

  Future<void> _saveDocuments(List<_Document> documents) async {
    if (_saving case final pending?) {
      await pending;
      return _saveDocuments(documents);
    }
    if (_disposed) return;
    final saving = _writeDocuments(documents);
    _saving = saving;
    notifyListeners();
    try {
      await saving;
    } finally {
      if (_saving == saving) _saving = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _writeDocuments(List<_Document> documents) async {
    for (final document in documents) {
      if (!_documents.contains(document) || !document.dirty) continue;
      final text = document.buffer.text;
      final bytes = document.encode(text);
      if (bytes.length > _editorFileLimit) {
        throw ProjectEditorException(
          'The file exceeds the editor size limit.',
          path: document.relative,
        );
      }
      try {
        await _saveFile(document, bytes);
      } on FileSystemException {
        throw ProjectEditorException(
          'Could not save this file.',
          path: document.relative,
        );
      }
      document.bytes = bytes;
      document.savedText = text;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _openRequest++;
    _clearDocuments();
    super.dispose();
  }
}

Future<List<int>> _readFile(File file) async {
  final input = await file.open();
  try {
    final bytes = await input.read(_editorFileLimit + 1);
    if (bytes.length > _editorFileLimit) {
      throw const ProjectEditorException(
        'The file exceeds the editor size limit.',
      );
    }
    return bytes;
  } finally {
    await input.close();
  }
}

String _decodeFile(List<int> bytes) {
  try {
    final text = utf8.decode(bytes);
    if (!_nonText.hasMatch(text)) return text;
  } on FormatException {
    // The editor only supports UTF-8 text.
  }
  throw const ProjectEditorException('Open a UTF-8 text file to edit it.');
}

Future<void> _saveFile(_Document document, List<int> bytes) async {
  Future<void> checkOriginal() async {
    final path = await resolveProjectPath(
      document.root,
      document.relative,
      directory: false,
    );
    if (path != document.file.path ||
        !listEquals(await _readFile(document.file), document.bytes)) {
      throw ProjectEditorException(
        'This file changed outside PomeCode. Review it before saving.',
        path: document.relative,
      );
    }
  }

  await checkOriginal();
  final staging = await document.file.parent.createTemp('.pome-save-');
  final pending = File('${staging.path}${Platform.pathSeparator}buffer');
  try {
    await pending.writeAsBytes(bytes, flush: true);
    await checkOriginal();
    await pending.rename(document.file.path);
  } finally {
    if (await pending.exists()) await pending.delete();
    await staging.delete();
  }
}

int _position(String text, int line, int? column) {
  var start = 0;
  for (var index = 1; index < line; index++) {
    final next = text.indexOf('\n', start);
    if (next < 0) return text.length;
    start = next + 1;
  }
  final end = text.indexOf('\n', start);
  final limit = end < 0
      ? text.length
      : end > start && text.codeUnitAt(end - 1) == 13
      ? end - 1
      : end;
  // Compiler columns count UTF-8 bytes. Keep the caret on a character boundary.
  var bytes = 0;
  var offset = start;
  for (final codepoint in text.substring(start, limit).runes) {
    final width = codepoint < 0x80
        ? 1
        : codepoint < 0x800
        ? 2
        : codepoint < 0x10000
        ? 3
        : 4;
    if (bytes + width > (column ?? 1) - 1) break;
    bytes += width;
    offset += codepoint >= 0x10000 ? 2 : 1;
  }
  return offset;
}

class ProjectEditor extends StatefulWidget {
  const ProjectEditor({
    super.key,
    required this.controller,
    this.saveEnabled = true,
  });

  final ProjectEditorController controller;
  final bool saveEnabled;

  @override
  State<ProjectEditor> createState() => _ProjectEditorState();
}

class _ProjectEditorState extends State<ProjectEditor> {
  final _focus = FocusNode(debugLabel: 'Project editor');
  final _scroll = ScrollController();
  int _focusRequest = -1;

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _revealSelection(_Document document) {
    final request = widget.controller._focusRequest;
    if (request == _focusRequest) return;
    _focusRequest = request;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.controller._selected != document) return;
      _focus.requestFocus();
      final selection = document.buffer.selection;
      if (selection.isValid) {
        _focus.context
            ?.findAncestorStateOfType<EditableTextState>()
            ?.bringIntoView(selection.extent);
      }
    });
  }

  Future<void> _save() async {
    if (!widget.saveEnabled) return;
    try {
      await widget.controller._saveSelected();
    } on ProjectEditorException catch (error) {
      if (!mounted) return;
      final detail = error.path == null ? '' : '\n${error.path}';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${context.tr(error.message)}$detail')),
      );
    }
  }

  Future<void> _close(_Document document) async {
    if (document.dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(dialogContext.tr('Discard unsaved changes?')),
          content: Text(document.relative),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(dialogContext.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(dialogContext.tr('Discard')),
            ),
          ],
        ),
      );
      if (!mounted || discard != true) return;
    }
    widget.controller._close(document);
  }

  Widget _tabs(ProjectEditorController controller, GlassPalette colors) => Row(
    children: [
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final document in controller._documents)
                Material(
                  color: controller._selected == document
                      ? colors.well
                      : Colors.transparent,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: document.relative,
                        child: TextButton(
                          onPressed: () => controller._select(document),
                          child: Text(
                            '${document.name}${document.dirty ? ' ●' : ''}',
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: context.tr('Close file'),
                        visualDensity: VisualDensity.compact,
                        iconSize: 14,
                        onPressed: controller.isSaving
                            ? null
                            : () => _close(document),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: context.tr('Save file'),
        icon: const Icon(Icons.save_outlined, size: 17),
        onPressed:
            !widget.saveEnabled ||
                controller.isSaving ||
                !(controller._selected?.dirty ?? false)
            ? null
            : _save,
      ),
    ],
  );

  Widget _editingArea(_Document document, GlassPalette colors) {
    _revealSelection(document);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Scrollbar(
                controller: _scroll,
                child: TextField(
                  controller: document.buffer,
                  focusNode: _focus,
                  scrollController: _scroll,
                  decoration: null,
                  style: TextStyle(
                    color: colors.ink,
                    fontFamily: 'Consolas',
                    fontSize: 14,
                    height: 1.5,
                  ),
                  cursorColor: colors.accent,
                  maxLines: null,
                  expands: true,
                  readOnly: widget.controller.isSaving,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  autocorrect: false,
                  enableSuggestions: false,
                  smartDashesType: SmartDashesType.disabled,
                  smartQuotesType: SmartQuotesType.disabled,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: Text(
              document.relative,
              style: TextStyle(color: colors.muted, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final colors = GlassPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final document = controller._selected;
        if (document == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                context.tr('Select a file from the project tree.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.muted),
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _tabs(controller, colors),
            Divider(height: 1, color: colors.hairline),
            Expanded(child: _editingArea(document, colors)),
          ],
        );
      },
    );
  }
}
