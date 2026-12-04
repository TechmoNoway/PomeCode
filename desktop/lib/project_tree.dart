import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'project_files.dart';

class ProjectTree extends StatefulWidget {
  const ProjectTree({
    super.key,
    required this.root,
    required this.selected,
    required this.onOpen,
  });

  final String? root;
  final String? selected;
  final ValueChanged<String> onOpen;

  @override
  State<ProjectTree> createState() => _ProjectTreeState();
}

typedef _Entry = ({String name, String relative, bool directory});
typedef _Row = ({_Entry? entry, int depth, String? status});

class _Folder {
  List<_Entry>? children;
  bool failed = false;
}

class _ProjectTreeState extends State<ProjectTree> {
  final _expanded = <String>{};
  final _folders = <String, _Folder>{};
  Future<String>? _root;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(ProjectTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.root != oldWidget.root) {
      _reset();
    } else if (widget.selected != oldWidget.selected) {
      _expandSelection();
    }
  }

  void _reset() {
    _expanded.clear();
    _folders.clear();
    final root = widget.root;
    _root = root == null || root.isEmpty ? null : resolveProjectRoot(root);
    if (_root != null) _load('');
    _expandSelection();
  }

  void _expandSelection() {
    final selected = widget.selected;
    if (selected == null || _root == null) return;
    var slash = selected.indexOf('/');
    while (slash != -1) {
      final parent = selected.substring(0, slash);
      if (_expanded.add(parent)) _load(parent);
      slash = selected.indexOf('/', slash + 1);
    }
  }

  void _toggle(String path) {
    setState(() {
      if (!_expanded.remove(path)) {
        _expanded.add(path);
        _load(path);
      }
    });
  }

  Future<void> _load(String relative) async {
    final root = _root;
    if (root == null || _folders.containsKey(relative)) return;
    final folder = _Folder();
    _folders[relative] = folder;
    try {
      final canonicalRoot = await root;
      final directory = Directory(
        relative.isEmpty
            ? canonicalRoot
            : await resolveProjectPath(
                canonicalRoot,
                relative,
                directory: true,
              ),
      );
      final children = <_Entry>[];
      await for (final item in directory.list(followLinks: false)) {
        if (!mounted || root != _root) return;
        final name = item.path.split(Platform.pathSeparator).last;
        final path = relative.isEmpty ? name : '$relative/$name';
        if (item is! File && item is! Directory) continue;
        if (item is Directory && _skipDirectory(name, path)) continue;
        children.add((
          name: name,
          relative: path,
          directory: item is Directory,
        ));
      }
      children.sort((left, right) {
        if (left.directory != right.directory) return left.directory ? -1 : 1;
        final alphabetical = left.name.toLowerCase().compareTo(
          right.name.toLowerCase(),
        );
        return alphabetical == 0
            ? left.name.compareTo(right.name)
            : alphabetical;
      });
      if (mounted && root == _root) setState(() => folder.children = children);
    } on FileSystemException {
      if (mounted && root == _root) setState(() => folder.failed = true);
    } on ProjectEditorException {
      if (mounted && root == _root) setState(() => folder.failed = true);
    }
  }

  bool _skipDirectory(String name, String path) {
    return const {
          '.dart_tool',
          '.git',
          '.symlinks',
          'deriveddata',
          'node_modules',
          'pods',
          'xcuserdata',
        }.contains(name.toLowerCase()) ||
        path.toLowerCase() == 'build' ||
        name.startsWith('.pome-save-');
  }

  void _appendRows(List<_Row> rows, String path, int depth) {
    final folder = _folders[path];
    final children = folder?.children;
    if (children == null) {
      rows.add((
        entry: null,
        depth: depth,
        status: folder?.failed == true
            ? 'Could not read this folder.'
            : 'Loading project files…',
      ));
    } else if (children.isEmpty) {
      rows.add((entry: null, depth: depth, status: 'No files here.'));
    } else {
      for (final child in children) {
        rows.add((entry: child, depth: depth, status: null));
        if (_expanded.contains(child.relative)) {
          _appendRows(rows, child.relative, depth + 1);
        }
      }
    }
  }

  Widget _row(_Row row, GlassPalette colors) {
    final indent = 8.0 + min(row.depth * 12.0, 72.0);
    final entry = row.entry;
    if (entry == null) {
      return Padding(
        padding: EdgeInsets.only(left: indent, right: 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            context.tr(row.status!),
            style: TextStyle(color: colors.muted, fontSize: 12),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    final expanded = _expanded.contains(entry.relative);
    final selected = !entry.directory && widget.selected == entry.relative;
    return Semantics(
      button: true,
      selected: selected,
      expanded: entry.directory ? expanded : null,
      child: Material(
        color: selected ? colors.well : Colors.transparent,
        child: InkWell(
          onTap: entry.directory
              ? () => _toggle(entry.relative)
              : () => widget.onOpen(entry.relative),
          child: Padding(
            padding: EdgeInsets.only(left: indent, right: 8),
            child: Row(
              children: [
                if (entry.directory)
                  Icon(
                    expanded ? Icons.expand_more : Icons.chevron_right,
                    color: colors.muted,
                    size: 16,
                  )
                else
                  const SizedBox(width: 16),
                Icon(
                  entry.directory
                      ? Icons.folder_outlined
                      : Icons.description_outlined,
                  color: selected ? colors.accent : colors.muted,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Tooltip(
                    message: entry.name,
                    child: Text(
                      entry.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.ink, fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final rows = <_Row>[];
    if (_root != null) _appendRows(rows, '', 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, right: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(context.tr('Project files'), style: sectionTitle),
              ),
              IconButton(
                tooltip: context.tr('Refresh project files'),
                onPressed: _root == null ? null : () => setState(_reset),
                icon: const Icon(Icons.refresh_rounded, size: 16),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.hairline),
        Expanded(
          child: _root == null
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    context.tr('Choose a project folder to browse its files.'),
                    style: TextStyle(color: colors.muted, fontSize: 13),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: rows.length,
                  itemExtent: 28,
                  itemBuilder: (context, index) => _row(rows[index], colors),
                ),
        ),
      ],
    );
  }
}
