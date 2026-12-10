import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'project_dependencies.dart';

class DependenciesPanel extends StatefulWidget {
  const DependenciesPanel({
    super.key,
    required this.root,
    this.xcodeTarget,
    this.flutter = false,
  });

  final String root;
  final String? xcodeTarget;
  final bool flutter;

  @override
  State<DependenciesPanel> createState() => _DependenciesPanelState();
}

class _DependenciesPanelState extends State<DependenciesPanel> {
  final _expanded = <DependencyManager, bool>{};
  late Future<List<DependencyLockfile>> _lockfiles;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(DependenciesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.root != oldWidget.root ||
        widget.xcodeTarget != oldWidget.xcodeTarget ||
        widget.flutter != oldWidget.flutter) {
      _expanded.clear();
      _reload();
    }
  }

  void _reload() {
    _lockfiles = readProjectDependencies(
      widget.root,
      xcodeTarget: widget.xcodeTarget,
      flutter: widget.flutter,
    );
  }

  String _managerLabel(DependencyManager manager) => switch (manager) {
    DependencyManager.cocoaPods => 'CocoaPods',
    DependencyManager.swiftPackageManager => 'Swift Package Manager',
    DependencyManager.flutterPub => 'Flutter Pub',
  };

  Widget _groupHeading(
    DependencyManager manager, {
    required bool canExpand,
    required bool expanded,
    required GlassPalette colors,
  }) => Semantics(
    header: true,
    button: canExpand,
    expanded: canExpand ? expanded : null,
    child: Material(
      color: colors.well,
      child: InkWell(
        onTap: canExpand
            ? () => setState(() => _expanded[manager] = !expanded)
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.tr(_managerLabel(manager)),
                  style: TextStyle(
                    color: colors.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (canExpand)
                Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: 17,
                  color: colors.muted,
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _lockfile(DependencyLockfile lockfile, GlassPalette colors) {
    final path = lockfile.path;
    final status = switch (lockfile.status) {
      LockfileStatus.missing => 'Lockfile not found.',
      LockfileStatus.unreadable => 'Could not read this lockfile.',
      LockfileStatus.ready =>
        lockfile.dependencies.isEmpty ? 'No dependencies are locked.' : null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(9, 4, 9, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (path != null)
            Tooltip(
              message: path,
              excludeFromSemantics: true,
              child: Text(
                path,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.muted, fontSize: 11),
              ),
            ),
          if (status != null)
            Text(
              context.tr(status),
              style: TextStyle(color: colors.muted, fontSize: 12),
            ),
        ],
      ),
    );
  }

  Widget _dependency(ProjectDependency item, GlassPalette colors) => Tooltip(
    message: '${item.name} ${item.version}',
    excludeFromSemantics: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(13, 1, 9, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.name,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.ink, fontSize: 12),
          ),
          Text(
            item.version,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.muted, fontSize: 11),
          ),
        ],
      ),
    ),
  );

  Widget _dependencyList(
    List<DependencyLockfile> lockfiles,
    GlassPalette colors,
  ) {
    final withPackages = {
      for (final file in lockfiles)
        if (file.dependencies.isNotEmpty) file.manager,
    };
    final preferred = withPackages.length == 1 ? withPackages.single : null;
    final rows = <WidgetBuilder>[];
    for (final manager in const [
      DependencyManager.swiftPackageManager,
      DependencyManager.cocoaPods,
      DependencyManager.flutterPub,
    ]) {
      final files = lockfiles.where((file) => file.manager == manager);
      if (!widget.flutter &&
          manager == DependencyManager.flutterPub &&
          files.every((file) => file.status == LockfileStatus.missing)) {
        continue;
      }
      final canExpand = files.any((file) => file.dependencies.isNotEmpty);
      final expanded = _expanded[manager] ?? manager == preferred;
      rows.add(
        (_) => _groupHeading(
          manager,
          canExpand: canExpand,
          expanded: expanded,
          colors: colors,
        ),
      );
      for (final file in files) {
        rows.add((_) => _lockfile(file, colors));
        if (expanded) {
          for (final dependency in file.dependencies) {
            rows.add((_) => _dependency(dependency, colors));
          }
        }
      }
    }
    return ListView.builder(
      key: ValueKey(widget.root),
      primary: false,
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index](context),
    );
  }

  Widget _message(String message, GlassPalette colors) => Padding(
    padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
    child: Text(
      context.tr(message),
      style: TextStyle(color: colors.muted, fontSize: 12),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 9, right: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('Lockfiles'),
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ),
              IconButton(
                tooltip: context.tr('Refresh dependencies'),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(_reload),
                icon: Icon(
                  Icons.refresh_rounded,
                  color: colors.muted,
                  size: 16,
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.hairline),
        Expanded(
          child: FutureBuilder<List<DependencyLockfile>>(
            future: _lockfiles,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return _message('Reading lockfiles…', colors);
              }
              if (snapshot.data case final files?) {
                return _dependencyList(files, colors);
              }
              return _message('Could not load project lockfiles.', colors);
            },
          ),
        ),
      ],
    );
  }
}
