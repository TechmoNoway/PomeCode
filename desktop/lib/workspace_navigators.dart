import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_log.dart';
import 'language.dart';
import 'project_editor.dart';
import 'project_files.dart';

typedef ProjectMatch = ({String path, int line, int column, String excerpt});

class ProjectSearch extends StatefulWidget {
  const ProjectSearch({
    super.key,
    required this.root,
    required this.editor,
    required this.onOpen,
    this.focusNode,
  });
  final String root;
  final ProjectEditorController editor;
  final ValueChanged<ProjectMatch> onOpen;
  final FocusNode? focusNode;

  @override
  State<ProjectSearch> createState() => _ProjectSearchState();
}

class _ProjectSearchState extends State<ProjectSearch> {
  final _query = TextEditingController();
  final _replacement = TextEditingController();
  bool _replaceMode = false;
  bool _replacing = false;
  final _hits = <ProjectMatch>[];
  Timer? _timer;
  int _generation = 0;
  bool _searching = false;
  bool _limited = false;

  void _changed(String value) {
    _timer?.cancel();
    final generation = ++_generation;
    setState(() {
      _hits.clear();
      _limited = false;
      _searching = value.isNotEmpty;
    });
    if (_searching) {
      _timer = Timer(
        const Duration(milliseconds: 220),
        () => _scan(value, generation),
      );
    }
  }

  Future<void> _scan(String value, int generation) async {
    final folders = [Directory(widget.root)];
    final query = RegExp(RegExp.escape(value), caseSensitive: false);
    final found = <ProjectMatch>[];
    while (folders.isNotEmpty &&
        found.length < 201 &&
        generation == _generation) {
      try {
        await for (final entry in folders.removeLast().list(
          followLinks: false,
        )) {
          if (generation != _generation || found.length >= 201) break;
          final path = entry.path
              .substring(widget.root.length)
              .replaceAll('\\', '/')
              .replaceFirst(RegExp(r'^/'), '');
          if (entry is Directory) {
            if (!skipProjectDirectory(path.split('/').last, path)) {
              folders.add(entry);
            }
          } else if (entry is File) {
            try {
              final buffer = widget.editor.openText(path);
              if (buffer == null && await entry.length() > 512 * 1024) continue;
              final lines = const LineSplitter().convert(
                buffer ?? await entry.readAsString(),
              );
              for (int i = 0; i < lines.length && found.length < 201; i++) {
                final line = lines[i];
                final column = query.firstMatch(line)?.start ?? -1;
                if (column >= 0 && !line.contains('\x00')) {
                  found.add((
                    path: path,
                    line: i + 1,
                    column: utf8.encode(line.substring(0, column)).length + 1,
                    excerpt: line.trim(),
                  ));
                }
              }
            } on FileSystemException {
              continue;
            } on FormatException {
              continue;
            }
          }
        }
      } on FileSystemException {
        continue;
      }
    }
    if (mounted && generation == _generation) {
      setState(() {
        _hits.addAll(found.take(200));
        _limited = found.length > 200;
        _searching = false;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _generation++;
    _query.dispose();
    _replacement.dispose();
    super.dispose();
  }

  Future<void> _replace() async {
    final paths = _hits.map((e) => e.path).toSet();
    if (paths.isEmpty || _limited || _searching || _replacing) return;
    final pattern = RegExp(RegExp.escape(_query.text), caseSensitive: false);
    final replacement = _replacement.text;
    setState(() => _replacing = true);
    try {
      final count = await widget.editor.replaceInFiles(
        widget.root,
        paths,
        pattern,
        replacement,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.tr('Replacements')}: $count')),
        );
        _changed(_query.text);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _replacing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(8),
        child: TextField(
          controller: _query,
          focusNode: widget.focusNode,
          enabled: !_replacing,
          autofocus: true,
          onChanged: _changed,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 16),
            suffixIcon: IconButton(
              tooltip: context.tr('Find and replace'),
              icon: const Icon(Icons.find_replace, size: 16),
              onPressed: () => setState(() => _replaceMode = !_replaceMode),
            ),
            hintText: context.tr('Find in project'),
          ),
        ),
      ),
      if (_replaceMode) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextField(
            controller: _replacement,
            decoration: InputDecoration(
              isDense: true,
              hintText: context.tr('Replace with'),
            ),
          ),
        ),
        TextButton(
          onPressed: _limited || _searching || _hits.isEmpty || _replacing
              ? null
              : _replace,
          child: Text(
            context.tr('Replace all matches'),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
      if (_searching) const LinearProgressIndicator(minHeight: 2),
      if (!_searching && _query.text.isNotEmpty)
        Text(
          '${_hits.length}${_limited ? '+' : ''} ${context.tr('matches')}',
          style: const TextStyle(fontSize: 11),
        ),
      Expanded(
        child: ListView.builder(
          itemCount: _hits.length,
          itemBuilder: (context, i) {
            final hit = _hits[i];
            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              title: Text(
                '${hit.path}:${hit.line}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                hit.excerpt,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => widget.onOpen(hit),
            );
          },
        ),
      ),
    ],
  );
}

class IssueNavigator extends StatelessWidget {
  const IssueNavigator({super.key, required this.log, required this.onOpen});
  final BuildLog log;
  final ValueChanged<BuildLogEntry> onOpen;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: log,
    builder: (context, _) {
      final colors = GlassPalette.of(context);
      if (log.issueCount == 0) {
        return Center(
          child: Text(
            context.tr('No issues'),
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        );
      }
      final groups = <String, List<BuildLogEntry>>{};
      for (final issue in log.issues) {
        groups
            .putIfAbsent(issue.target ?? issue.source.label, () => [])
            .add(issue);
      }
      return ListView(
        primary: false,
        children: [
          for (final MapEntry(key: target, value: issues)
              in groups.entries) ...[
            Semantics(
              header: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                child: Text(
                  '$target · ${issues.length}',
                  style: TextStyle(color: colors.muted, fontSize: 11),
                ),
              ),
            ),
            for (final issue in issues) _issue(context, issue),
          ],
        ],
      );
    },
  );

  Widget _issue(BuildContext context, BuildLogEntry issue) {
    final error = issue.severity == BuildLogSeverity.error;
    final path = issue.relativeFile ?? issue.file;
    final location = [path, issue.line, issue.column].nonNulls.join(':');
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = error
        ? Theme.of(context).colorScheme.error
        : dark
        ? const Color(0xffffd490)
        : const Color(0xff895900);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      dense: true,
      leading: Tooltip(
        message: context.tr(error ? 'Error' : 'Warning'),
        child: Icon(
          error ? Icons.error_outline : Icons.warning_amber_rounded,
          color: color,
          size: 16,
        ),
      ),
      title: Text(issue.message, maxLines: 4, overflow: TextOverflow.ellipsis),
      subtitle: location.isEmpty
          ? null
          : Text(location, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: issue.relativeFile != null && (issue.line ?? 0) > 0
          ? () => onOpen(issue)
          : null,
    );
  }
}

class FileInspector extends StatefulWidget {
  const FileInspector({super.key, required this.root, required this.editor});
  final String root;
  final ProjectEditorController editor;
  @override
  State<FileInspector> createState() => _FileInspectorState();
}

class _FileInspectorState extends State<FileInspector> {
  bool _help = false;
  ProjectEditorController get editor => widget.editor;
  String get root => widget.root;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    Widget property(String name, String value) => Padding(
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(name),
            style: TextStyle(fontSize: 10, color: colors.muted),
          ),
          SelectableText(
            value,
            style: TextStyle(fontSize: 12, color: colors.ink),
          ),
        ],
      ),
    );
    return ListenableBuilder(
      listenable: editor,
      builder: (context, _) {
        final path = editor.selectedPath;
        final model = editor.storyboard;
        final object = model?.byId(editor.storyboardSelection);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 32,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final (help, label, icon) in [
                    (false, 'File properties', Icons.description_outlined),
                    (true, 'Quick Help', Icons.help_outline),
                  ])
                    IconButton(
                      tooltip: context.tr(label),
                      icon: Icon(
                        icon,
                        size: 15,
                        color: help == _help
                            ? const Color(0xff528fff)
                            : colors.muted,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(() => _help = help),
                    ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.hairline),
            Expanded(
              child: _help
                  ? _SymbolHelp(
                      key: ValueKey((root, path, editor.cursorSymbol)),
                      editor: editor,
                      root: root,
                    )
                  : path == null
                  ? Center(
                      child: Text(
                        context.tr('No selection'),
                        style: TextStyle(fontSize: 12, color: colors.muted),
                      ),
                    )
                  : ListView(
                      children: [
                        if (object != null && model != null) ...[
                          property('Selected object', object.name.local),
                          if ([
                            'label',
                            'button',
                            'textField',
                          ].contains(object.name.local))
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: TextFormField(
                                key: ValueKey((
                                  object.getAttribute('id'),
                                  model.caption(object),
                                )),
                                initialValue: model.caption(object),
                                enabled: !editor.isSaving,
                                decoration: InputDecoration(
                                  labelText: context.tr('Text'),
                                ),
                                onFieldSubmitted: (value) {
                                  model.setCaption(object, value);
                                  editor.saveStoryEdit();
                                },
                              ),
                            ),
                          property(
                            'Frame',
                            '${model.frame(object).left.round()}, ${model.frame(object).top.round()}   ${model.frame(object).width.round()} × ${model.frame(object).height.round()}',
                          ),
                          Divider(height: 1, color: colors.hairline),
                        ],
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 9, 4, 6),
                          child: Text(
                            context.tr('Identity and Type'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        property('Name', path.split('/').last),
                        property(
                          'Type',
                          path.contains('.')
                              ? path.split('.').last.toUpperCase()
                              : context.tr('Text'),
                        ),
                        property(
                          'Full path',
                          File.fromUri(
                            Directory(root).uri.resolveUri(Uri(path: path)),
                          ).path,
                        ),
                        Divider(color: colors.hairline, height: 16),
                        property('Text encoding', 'UTF-8'),
                        property('Line endings', editor.lineEndings),
                        property(
                          'Changes',
                          context.tr(
                            editor.isDirty(path) ? 'Modified' : 'Saved',
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _SymbolHelp extends StatefulWidget {
  const _SymbolHelp({super.key, required this.editor, required this.root});
  final ProjectEditorController editor;
  final String root;
  @override
  State<_SymbolHelp> createState() => _SymbolHelpState();
}

class _SymbolHelpState extends State<_SymbolHelp> {
  late final symbol = widget.editor.cursorSymbol;
  late final result = symbol == null
      ? null
      : widget.editor.definition(widget.root, symbol!);
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: result,
    builder: (context, snapshot) {
      final value = snapshot.data;
      return ListView(
        padding: const EdgeInsets.all(10),
        children: [
          Text(
            context.tr('Quick Help'),
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
          const SizedBox(height: 10),
          if (symbol == null)
            Text(context.tr('Select a symbol in the editor.'))
          else ...[
            SelectableText(
              symbol!,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            if (snapshot.connectionState == ConnectionState.waiting)
              const LinearProgressIndicator()
            else if (value != null) ...[
              SelectableText(
                value.declaration,
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
              ),
              if (value.doc.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: SelectableText(value.doc),
                ),
              TextButton(
                child: Text('${value.path}:${value.line}'),
                onPressed: () => widget.editor.open(
                  widget.root,
                  value.path,
                  line: value.line,
                ),
              ),
            ] else
              Text(
                context.tr('No declaration found in this project.'),
                style: const TextStyle(fontSize: 12),
              ),
          ],
        ],
      );
    },
  );
}
