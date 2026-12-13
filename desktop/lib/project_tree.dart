import 'dart:async';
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
    this.compact = false,
    this.filterFocus,
  });

  final String? root;
  final String? selected;
  final ValueChanged<String> onOpen;
  final bool compact;
  final FocusNode? filterFocus;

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
  final _filter = TextEditingController();
  List<_Entry> _matches = [];
  Timer? _filterTimer;
  int _filterRequest = 0;
  bool _openWhenReady = false;

  @override
  void dispose() {
    _filterRequest++;
    _filterTimer?.cancel();
    _filter.dispose();
    super.dispose();
  }

  void _filterChanged(String text) {
    _openWhenReady = false;
    final request = ++_filterRequest;
    _filterTimer?.cancel();
    setState(() => _matches = []);
    final query = text.trim().toLowerCase();
    if (query.isEmpty || _root == null) return;
    _filterTimer = Timer(const Duration(milliseconds: 180), () async {
      final root = await _root!;
      final stack = [Directory(root)];
      final matches = <_Entry>[];
      while (stack.isNotEmpty &&
          matches.length < 200 &&
          request == _filterRequest) {
        try {
          await for (final item in stack.removeLast().list(
            followLinks: false,
          )) {
            if (request != _filterRequest || matches.length == 200) break;
            final path = item.path
                .substring(root.length)
                .replaceAll('\\', '/')
                .replaceFirst(RegExp(r'^/'), '');
            final name = path.split('/').last;
            if (item is Directory && !skipProjectDirectory(name, path)) {
              stack.add(item);
            }
            if (item is File && path.toLowerCase().contains(query)) {
              matches.add((name: name, relative: path, directory: false));
            }
          }
        } on FileSystemException {
          continue;
        }
      }
      if (mounted && request == _filterRequest) {
        setState(
          () =>
              _matches = matches
                ..sort((a, b) => a.relative.compareTo(b.relative)),
        );
        if (_openWhenReady &&
            widget.filterFocus?.hasFocus == true &&
            _matches.isNotEmpty) {
          widget.onOpen(_matches.first.relative);
        }
        _openWhenReady = false;
      }
    });
  }

  Future<void> _newFile(String parent) async {
    final root = _root;
    if (root == null) return;
    var name = parent.isEmpty ? '' : '$parent/';
    final selected = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.tr('New file')),
        content: TextFormField(
          autofocus: true,
          initialValue: name,
          decoration: InputDecoration(labelText: c.tr('Project-relative path')),
          onChanged: (v) => name = v,
          onFieldSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(c.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, name),
            child: Text(c.tr('Create')),
          ),
        ],
      ),
    );
    if (selected == null || selected.trim().isEmpty || root != _root) return;
    try {
      final relative = normalizeProjectPath(selected.trim());
      final canonical = await root;
      final split = relative.lastIndexOf('/');
      final directory = split < 0
          ? canonical
          : await resolveProjectPath(
              canonical,
              relative.substring(0, split),
              directory: true,
            );
      await File('$directory/${relative.split('/').last}')
          .create(exclusive: true);
      if (!mounted || root != _root) return;
      setState(_reset);
      widget.onOpen(relative);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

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
    _filterTimer?.cancel();
    _filterRequest++;
    _filter.clear();
    _matches = [];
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
        if (item is Directory && skipProjectDirectory(name, path)) continue;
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
    final treeInset = widget.compact ? 6.0 : 8.0;
    final indentStep = widget.compact ? 10.0 : 12.0;
    final indent = treeInset + min(row.depth * indentStep, 72.0);
    final endInset = widget.compact ? 4.0 : 8.0;
    final entry = row.entry;
    if (entry == null) {
      return Padding(
        padding: EdgeInsets.only(left: indent, right: endInset),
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
      child: GestureDetector(
        onSecondaryTapUp: (details) async {
          final point = details.globalPosition;
          final size = Overlay.of(context).context.size!;
          final chosen = await showMenu<bool>(
            context: context,
            position: RelativeRect.fromRect(
              point & const Size(1, 1),
              Offset.zero & size,
            ),
            items: [
              PopupMenuItem(value: true, child: Text(context.tr('New file'))),
            ],
          );
          if (chosen == true && mounted) {
            final folder = entry.directory
                ? entry.relative
                : entry.relative
                      .split('/')
                      .take(entry.relative.split('/').length - 1)
                      .join('/');
            await _newFile(folder);
          }
        },
        child: Material(
          borderRadius: BorderRadius.circular(5),
          clipBehavior: Clip.antiAlias,
          color: selected ? colors.selection : Colors.transparent,
          child: InkWell(
            onTap: entry.directory
                ? () => _toggle(entry.relative)
                : () => widget.onOpen(entry.relative),
            child: Padding(
              padding: EdgeInsets.only(left: indent, right: endInset),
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
                        : entry.name.endsWith('.swift')
                        ? Icons.code
                        : Icons.description_outlined,
                    color: selected && entry.name.endsWith('.swift')
                        ? colors.accent
                        : colors.muted,
                    size: 16,
                  ),
                  SizedBox(width: widget.compact ? 4 : 6),
                  Expanded(
                    child: Tooltip(
                      message: _filter.text.isEmpty
                          ? entry.name
                          : entry.relative,
                      child: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected || entry.directory
                              ? colors.ink
                              : colors.muted,
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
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
    if (_root != null) {
      if (_filter.text.trim().isEmpty) {
        _appendRows(rows, '', 0);
      } else {
        rows.addAll(
          _matches.map((entry) => (entry: entry, depth: 0, status: null)),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.compact)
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
        if (!widget.compact) Divider(height: 1, color: colors.hairline),
        if (widget.compact &&
            widget.root != null &&
            !rows.any(
              (row) =>
                  row.depth == 0 &&
                  row.entry?.directory == true &&
                  row.entry!.name ==
                      widget.root!.split(Platform.pathSeparator).last,
            ))
          Tooltip(
            message: widget.root!,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              child: Row(
                children: [
                  Icon(
                    Icons.folder_open_outlined,
                    size: 15,
                    color: colors.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.root!.split(Platform.pathSeparator).last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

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
                  padding: EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: widget.compact ? 7 : 0,
                  ),
                  itemCount: rows.length,
                  itemExtent: 28,
                  itemBuilder: (context, index) => _row(rows[index], colors),
                ),
        ),
        Divider(height: 1, color: colors.hairline),
        SizedBox(
          height: 32,
          child: Row(
            children: [
              IconButton(
                tooltip: context.tr('New file'),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.add, size: 16),
                onPressed: _root == null ? null : () => _newFile(''),
              ),
              if (widget.compact)
                IconButton(
                  tooltip: context.tr('Refresh project files'),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  onPressed: _root == null ? null : () => setState(_reset),
                ),
              Expanded(
                child: TextField(
                  controller: _filter,
                  focusNode: widget.filterFocus,
                  onChanged: _filterChanged,
                  onEditingComplete: () {
                    if (_matches.isNotEmpty) {
                      widget.onOpen(_matches.first.relative);
                    } else {
                      _openWhenReady = true;
                    }
                  },
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    hintText: context.tr('Filter files'),
                  ),
                ),
              ),
              const SizedBox(width: 5),
            ],
          ),
        ),
      ],
    );
  }
}
