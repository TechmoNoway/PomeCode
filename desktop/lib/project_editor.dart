import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_log.dart';
import 'language.dart';
import 'project_files.dart';
import 'source_buffer.dart';
import 'storyboard.dart';

export 'project_files.dart' show ProjectEditorException;

enum ProjectOpenResult { opened, stale, superseded }

const _editorFileLimit = 512 * 1024;
const _utf8Bom = [0xef, 0xbb, 0xbf];
final _nonText = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1a\x1c-\x1f]');

class _Document {
  _Document(
    this.root,
    this.relative,
    this.file,
    this.bytes,
    this.savedText,
    this.modified,
  ) : buffer = SourceBuffer(
        savedText,
        RegExp(
          r"\.(swift|dart|m|mm|h|c|cpp|js|ts|kt)$",
          caseSensitive: false,
        ).hasMatch(relative),
      ),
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
  DateTime modified;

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
  String? _storySource, storyboardSelection, storyboardScene;
  StoryboardModel? _storyModel;
  bool designMode = true;
  StoryboardModel? get storyboard {
    final doc = _selected;
    if (doc == null || !doc.relative.endsWith('.storyboard')) return null;
    if (_storySource != doc.buffer.text) {
      _storySource = doc.buffer.text;
      try {
        _storyModel = StoryboardModel(_storySource!);
      } on Exception {
        _storyModel = null;
      }
    }
    return _storyModel;
  }

  void selectStoryObject(String? id) {
    storyboardSelection = id;
    notifyListeners();
  }

  void selectStoryScene(String? id) {
    storyboardScene = id;
    selectStoryObject(null);
  }

  void saveStoryEdit() {
    final doc = _selected, model = storyboard;
    if (doc == null || model == null || isSaving) return;
    doc.buffer.text = model.xml.toXmlString();
  }

  void addStoryObject(String type) {
    final model = storyboard;
    if (model == null || model.scenes.isEmpty || isSaving) return;
    final scene =
        model.scenes
            .where((e) => e.getAttribute('id') == storyboardScene)
            .firstOrNull ??
        model.scenes.first;
    storyboardSelection = model.add(type, scene);
    designMode = true;
    saveStoryEdit();
  }

  final _breakpoints = <String, Set<int>>{};
  Iterable<String> get breakpointArguments => [
    for (final file in _breakpoints.entries)
      for (final line in file.value) '${file.key}:$line',
  ];

  void _toggleBreakpoint(String path, int line) {
    final points = _breakpoints.putIfAbsent(path, () => {});
    if (!points.add(line)) points.remove(line);
    if (points.isEmpty) _breakpoints.remove(path);
    notifyListeners();
  }

  String? openText(String path) =>
      _documents.where((d) => d.relative == path).firstOrNull?.buffer.text;
  String get lineEndings => _selected?.useCrLf == true ? 'CRLF' : 'LF';

  String? get cursorSymbol {
    final buffer = _selected?.buffer;
    if (buffer == null || !buffer.selection.isValid) return null;
    final word = RegExp(r'[A-Za-z0-9_]');
    final offset = buffer.selection.start.clamp(0, buffer.text.length);
    var left = offset, right = offset;
    while (left > 0 && word.hasMatch(buffer.text[left - 1])) {
      left--;
    }
    while (right < buffer.text.length && word.hasMatch(buffer.text[right])) {
      right++;
    }
    return left == right ? null : buffer.text.substring(left, right);
  }

  Future<({String path, int line, String declaration, String doc})?> definition(
    String root,
    String symbol,
  ) async {
    final pattern = RegExp(
      r'^\s*(?:(?:public|private|open|fileprivate|internal|static|final|override|class)\s+)*(?:func|struct|class|let|var|enum|protocol|typealias|actor|extension)\s+' +
          RegExp.escape(symbol) +
          r'\b',
    );
    final checked = <String>{};
    ({String path, int line, String declaration, String doc})? match(
      String path,
      String text,
    ) {
      checked.add(path);
      final lines = const LineSplitter().convert(text);
      for (var i = 0; i < lines.length; i++) {
        if (!pattern.hasMatch(lines[i])) continue;
        var first = i;
        while (first > 0 && lines[first - 1].trimLeft().startsWith('///')) {
          first--;
        }
        return (
          path: path,
          line: i + 1,
          declaration: lines[i].trim(),
          doc: lines
              .sublist(first, i)
              .map((s) => s.trimLeft().substring(3).trimLeft())
              .join('\n'),
        );
      }
      return null;
    }

    for (final doc in [_selected, ..._documents].nonNulls) {
      if (checked.contains(doc.relative)) continue;
      final found = match(doc.relative, doc.buffer.text);
      if (found != null) return found;
    }
    final dirs = [Directory(root)];
    while (dirs.isNotEmpty && !_disposed) {
      try {
        await for (final item in dirs.removeLast().list(followLinks: false)) {
          final path = item.path
              .substring(root.length)
              .replaceAll('\\', '/')
              .replaceFirst(RegExp(r'^/'), '');
          if (item is Directory &&
              !skipProjectDirectory(path.split('/').last, path)) {
            dirs.add(item);
          }
          if (item is File &&
              path.endsWith('.swift') &&
              !checked.contains(path) &&
              await item.length() <= _editorFileLimit) {
            final found = match(path, await item.readAsString());
            if (found != null) return found;
          }
        }
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  Future<bool> jumpToDefinition() async {
    final active = _selected;
    final symbol = cursorSymbol;
    if (active == null || symbol == null) return false;
    final result = await definition(active.root, symbol);
    if (result == null || _disposed || _selected != active) return false;
    await open(active.root, result.path, line: result.line);
    return true;
  }

  void insertSnippet(String snippet) {
    final doc = _selected;
    if (doc == null || isSaving) return;
    final value = doc.buffer.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : start;
    doc.buffer.value = TextEditingValue(
      text: value.text.replaceRange(start, end, snippet),
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
    _select(doc);
  }

  String get cursorPosition {
    final buffer = _selected?.buffer;
    if (buffer == null) return '';
    final offset = buffer.selection.extentOffset.clamp(0, buffer.text.length);
    final prefix = buffer.text.substring(0, offset);
    return 'Ln ${1 + '\n'.allMatches(prefix).length}   Col ${offset - prefix.lastIndexOf('\n')}';
  }

  void toggleCurrentBreakpoint() {
    final doc = _selected;
    if (doc == null || !doc.buffer.selection.isValid) return;
    final prefix = doc.buffer.text.substring(
      0,
      doc.buffer.selection.extentOffset,
    );
    _toggleBreakpoint(doc.relative, 1 + '\n'.allMatches(prefix).length);
  }

  String? get selectedPath => _selected?.relative;

  void focusSelected() {
    if (_selected case final document?) _select(document);
  }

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
          stat.modified,
        );
        if (document == null) {
          replacement.buffer.selection = const TextSelection.collapsed(
            offset: 0,
          );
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
        replacement.buffer.addListener(_bufferChanged);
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

  void _moveTab(_Document document, _Document target) {
    final index = _documents.indexOf(target);
    if (index == -1 || document == target || !_documents.remove(document)) {
      return;
    }
    _documents.insert(index, document);
    notifyListeners();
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
    _storySource = null;
    _storyModel = null;
    storyboardScene = null;
    storyboardSelection = null;
    _breakpoints.clear();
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

  Future<int> replaceInFiles(
    String root,
    Iterable<String> paths,
    RegExp pattern,
    String replacement,
  ) async {
    if (isSaving) throw const ProjectEditorException('A save is in progress.');
    final previous = _selected;
    final documents = <_Document>[];
    for (final path in paths.toSet()) {
      if (await open(root, path) != ProjectOpenResult.opened) {
        throw const ProjectEditorException(
          'The active file changed during replacement.',
        );
      }
      documents.add(_selected!);
    }
    if (_disposed || isSaving || !documents.every(_documents.contains)) {
      return 0;
    }
    var count = 0;
    for (final doc in documents) {
      final updated = doc.buffer.text.replaceAllMapped(pattern, (match) {
        count++;
        return replacement;
      });
      if (updated != doc.buffer.text) doc.buffer.text = updated;
    }
    if (previous != null && _documents.contains(previous)) _select(previous);
    return count;
  }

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
      document.modified = DateTime.now();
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

class ProjectEditorTabs extends StatelessWidget {
  const ProjectEditorTabs({
    super.key,
    required this.controller,
    required this.dragRegion,
    this.tools = const [],
    this.filesActive = true,
    this.onSelectFile,
  });

  final ProjectEditorController controller;
  final Widget dragRegion;
  final List<EditorTitleTab> tools;
  final bool filesActive;
  final VoidCallback? onSelectFile;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => LayoutBuilder(
        builder: (context, bounds) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: bounds.maxWidth),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final document in controller._documents)
                      KeyedSubtree(
                        key: ValueKey(document.relative),
                        child: _tab(context, document),
                      ),
                    ...tools,
                  ],
                ),
              ),
            ),
            Expanded(child: dragRegion),
          ],
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, _Document document) {
    final swift = document.name.endsWith('.swift');
    final tab = EditorTitleTab(
      title: '${document.name}${document.dirty ? ' ●' : ''}',
      filePath: document.relative,
      icon: swift ? Icons.code_rounded : Icons.description_outlined,
      iconColor: swift
          ? (Theme.of(context).brightness == Brightness.dark
                ? const Color(0xffeca173)
                : const Color(0xff9c4923))
          : null,
      selected: filesActive && controller._selected == document,
      onSelect: () {
        onSelectFile?.call();
        controller._select(document);
      },
      closeLabel: context.tr('Close file'),
      onClose: controller.isSaving
          ? null
          : () => _closeEditorTab(context, controller, document),
    );
    final colors = GlassPalette.of(context);
    return DragTarget<_Document>(
      onWillAcceptWithDetails: (d) => d.data != document,
      onAcceptWithDetails: (d) => controller._moveTab(d.data, document),
      builder: (context, candidates, _) => ColoredBox(
        color: candidates.isEmpty
            ? Colors.transparent
            : colors.accent.withValues(alpha: .24),
        child: Draggable<_Document>(
          data: document,
          axis: Axis.horizontal,
          maxSimultaneousDrags: 1,
          feedback: Material(
            color: colors.toolbar,
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Text(
                tab.title,
                style: TextStyle(color: colors.ink, fontSize: 13),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: .45, child: tab),
          child: GestureDetector(
            onSecondaryTapUp: (details) async {
              final overlay =
                  Overlay.of(context).context.findRenderObject()! as RenderBox;
              final anchor = overlay.globalToLocal(details.globalPosition);
              final action = await showMenu<String>(
                context: context,
                position: RelativeRect.fromRect(
                  anchor & Size.zero,
                  Offset.zero & overlay.size,
                ),
                items: [
                  PopupMenuItem(
                    value: 'copy',
                    child: Text(context.tr('Copy relative path')),
                  ),
                  PopupMenuItem(
                    value: 'close',
                    enabled: tab.onClose != null,
                    child: Text(tab.closeLabel),
                  ),
                ],
              );
              if (!context.mounted ||
                  !controller._documents.contains(document)) {
                return;
              }
              if (action == 'copy') {
                await Clipboard.setData(ClipboardData(text: document.relative));
              } else if (action == 'close' && !controller.isSaving) {
                tab.onClose?.call();
              }
            },
            child: tab,
          ),
        ),
      ),
    );
  }
}

class EditorTitleTab extends StatefulWidget {
  const EditorTitleTab({
    super.key,
    required this.title,
    required this.icon,
    required this.selected,
    required this.onSelect,
    required this.closeLabel,
    required this.onClose,
    this.filePath,
    this.iconColor,
  });

  final String title, closeLabel;
  final IconData icon;
  final Color? iconColor;
  final String? filePath;
  final bool selected;
  final VoidCallback onSelect;
  final VoidCallback? onClose;

  @override
  State<EditorTitleTab> createState() => _EditorTitleTabState();
}

class _EditorTitleTabState extends State<EditorTitleTab> {
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    if (widget.selected) _reveal();
  }

  @override
  void didUpdateWidget(EditorTitleTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected && !oldWidget.selected) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.selected) return;
      final position = Scrollable.maybeOf(
        context,
        axis: Axis.horizontal,
      )?.position;
      final render = context.findRenderObject();
      if (position == null || render == null) return;
      position.ensureVisible(
        render,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
      position.ensureVisible(
        render,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final base = widget.selected ? colors.selection : Colors.transparent;
    final background = _hovered
        ? Color.alphaBlend(colors.ink.withValues(alpha: .075), base)
        : base;
    final focusBorder = WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? BorderSide(color: colors.muted)
          : BorderSide.none,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Material(
          color: background,
          animationDuration: motionDuration(context, 110),
          borderRadius: BorderRadius.circular(6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                selected: widget.selected,
                tooltip: widget.filePath,
                child: TextButton.icon(
                  onPressed: widget.onSelect,
                  style: TextButton.styleFrom(
                    foregroundColor: widget.selected
                        ? colors.ink
                        : colors.muted,
                    overlayColor: Colors.transparent,
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.zero,
                    ),
                  ).copyWith(side: focusBorder),
                  icon: Icon(
                    widget.icon,
                    color: widget.selected
                        ? widget.iconColor ?? colors.ink
                        : colors.muted,
                    size: 15,
                  ),
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 174),
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: widget.selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                style: IconButton.styleFrom(
                  overlayColor: Colors.transparent,
                  minimumSize: const Size(26, 30),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ).copyWith(side: focusBorder),
                iconSize: 14,
                onPressed: widget.onClose,
                icon: Icon(
                  Icons.close_rounded,
                  semanticLabel: widget.closeLabel,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _closeEditorTab(
  BuildContext context,
  ProjectEditorController controller,
  _Document document,
) async {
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
    if (!context.mounted || discard != true) return;
  }
  controller._close(document);
}

class ProjectEditor extends StatefulWidget {
  const ProjectEditor({
    super.key,
    required this.controller,
    this.saveEnabled = true,
    this.showTabs = true,
    this.projectLabel,
    this.diagnostics,
    this.diagnosticsCapturedAt,
  });

  final ProjectEditorController controller;
  final bool saveEnabled;
  final bool showTabs;
  final String? projectLabel;
  final BuildLog? diagnostics;
  final DateTime? diagnosticsCapturedAt;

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

  Widget _saveButton() => IconButton(
    tooltip: context.tr('Save file'),
    icon: const Icon(Icons.save_outlined, size: 16),
    onPressed:
        !widget.saveEnabled ||
            widget.controller.isSaving ||
            !(widget.controller._selected?.dirty ?? false)
        ? null
        : _save,
  );

  Future<void> _find(_Document document) async {
    var query = '';
    final text = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.tr('Find in file')),
        content: TextField(
          autofocus: true,
          onChanged: (v) => query = v,
          onSubmitted: (v) => Navigator.pop(dialog, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, query),
            child: Text(context.tr('Search')),
          ),
        ],
      ),
    );
    if (!mounted ||
        text == null ||
        text.isEmpty ||
        widget.controller._selected != document) {
      return;
    }
    final value = document.buffer.value;
    var start = value.text.indexOf(
      text,
      value.selection.isValid ? value.selection.end : 0,
    );
    if (start < 0) start = value.text.indexOf(text);
    if (start < 0) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('No matches'))));
      return;
    }
    document.buffer.selection = TextSelection(
      baseOffset: start,
      extentOffset: start + text.length,
    );
    widget.controller._select(document);
  }

  Widget _jumpBar(_Document document) {
    final declarations = RegExp(
      r'^\s*(?:(?:private|public|static|override|final|open|class)\s+)*(?:struct|class|enum|actor|protocol|extension|func|var|let)\s+([A-Za-z_]\w*)',
      multiLine: true,
    );
    return SizedBox(
      height: widget.showTabs ? 28 : 31,
      child: Row(
        children: [
          const SizedBox(width: 8),
          const Icon(Icons.folder_open_outlined, size: 14),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              [
                if (widget.projectLabel != null &&
                    document.relative.split('/').first != widget.projectLabel)
                  widget.projectLabel!,
                ...document.relative.split('/'),
              ].join('  ›  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: GlassPalette.of(context).muted,
              ),
            ),
          ),
          PopupMenuButton<int>(
            tooltip: context.tr('Jump to symbol'),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.list, size: 16),
            itemBuilder: (context) => [
              for (final match in declarations.allMatches(document.buffer.text))
                PopupMenuItem(value: match.start, child: Text(match[1]!)),
            ],
            onSelected: (offset) {
              document.buffer.selection = TextSelection.collapsed(
                offset: offset,
              );
              widget.controller._select(document);
            },
          ),
          IconButton(
            tooltip: context.tr('Find in file'),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.search, size: 15),
            onPressed: () => _find(document),
          ),
          if (!widget.showTabs) _saveButton(),
        ],
      ),
    );
  }

  Widget _editingArea(_Document document, GlassPalette colors) {
    _revealSelection(document);
    final capturedAt = widget.diagnosticsCapturedAt;
    final showDiagnostics =
        !document.dirty &&
        capturedAt != null &&
        !document.modified.isAfter(capturedAt);
    final numbers = SourceLineNumbers(
      document.buffer.text,
      () => _focus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.renderEditable,
      colors.muted,
      _scroll,
      widget.controller._breakpoints[document.relative] ?? const {},
      errorLines: showDiagnostics
          ? widget.diagnostics?.errorLinesFor(document.relative) ?? const {}
          : const {},
      errorColor: Theme.of(context).colorScheme.error,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f9):
            widget.controller.toggleCurrentBreakpoint,
        const SingleActivator(LogicalKeyboardKey.f12): () async {
          if (!await widget.controller.jumpToDefinition() && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  context.tr('No declaration found in this project.'),
                ),
              ),
            );
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _find(document),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _jumpBar(document),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 6, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 52,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (details) {
                        final line = numbers.lineAt(details.localPosition.dy);
                        if (line != null) {
                          widget.controller._toggleBreakpoint(
                            document.relative,
                            line,
                          );
                        }
                      },
                      child: CustomPaint(painter: numbers),
                    ),
                  ),
                  Expanded(
                    child: CustomPaint(
                      painter: CurrentLineHighlight(
                        numbers.editable,
                        document.buffer.selection,
                        _scroll,
                        colors.ink.withValues(alpha: .04),
                      ),
                      child: Scrollbar(
                        controller: _scroll,
                        child: TextField(
                          controller: document.buffer,
                          focusNode: _focus,
                          scrollController: _scroll,
                          decoration: null,
                          style: TextStyle(
                            color: colors.ink,
                            fontFamily: 'Cascadia Mono',
                            fontFamilyFallback: const ['Consolas', 'monospace'],
                            fontSize: 14,
                            height: 23 / 14,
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
                ],
              ),
            ),
          ),
          if (widget.showTabs)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Text(
                widget.controller.cursorPosition,
                textAlign: TextAlign.right,
                style: TextStyle(color: colors.muted, fontSize: 11),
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
            if (widget.showTabs) ...[
              Row(
                children: [
                  Expanded(
                    child: ProjectEditorTabs(
                      controller: controller,
                      dragRegion: const SizedBox.shrink(),
                    ),
                  ),
                  _saveButton(),
                ],
              ),
              Divider(height: 1, color: colors.hairline),
            ],
            if (document.relative.endsWith('.storyboard'))
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    for (final mode in [true, false])
                      TextButton(
                        onPressed: mode && controller.storyboard == null
                            ? null
                            : () =>
                                  setState(() => controller.designMode = mode),
                        child: Text(
                          context.tr(mode ? 'Design' : 'Source'),
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: controller.designMode && controller.storyboard != null
                  ? StoryboardCanvas(
                      model: controller.storyboard!,
                      selected: controller.storyboardSelection,
                      sceneId: controller.storyboardScene,
                      select: controller.selectStoryObject,
                      selectScene: controller.selectStoryScene,
                      onEdit: controller.saveStoryEdit,
                    )
                  : _editingArea(document, colors),
            ),
          ],
        );
      },
    );
  }
}
