import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'build_log.dart';
import 'dependencies_panel.dart';
import 'language.dart';
import 'studio_controls.dart';
import 'workspace_navigators.dart';
import 'workspace_terminal.dart';

enum WorkspacePanelTab {
  output('Output', Icons.subject_rounded),
  warnings('Issues', Icons.warning_amber_rounded),
  terminal('Terminal', Icons.terminal_rounded),
  debug('Debug area', Icons.bug_report_outlined),
  dependencies('Dependencies', Icons.inventory_2_outlined);

  const WorkspacePanelTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class WorkspacePanel extends StatelessWidget {
  const WorkspacePanel({
    super.key,
    required this.root,
    required this.xcodeTarget,
    required this.flutter,
    required this.tab,
    required this.visible,
    required this.log,
    required this.output,
    required this.debug,
    required this.onOpenLocation,
    required this.onSelect,
    required this.onClose,
  });

  final String root;
  final String? xcodeTarget;
  final bool flutter;
  final WorkspacePanelTab tab;
  final bool visible;
  final BuildLog log;
  final Widget output;
  final Widget? debug;
  final ValueChanged<BuildLogEntry> onOpenLocation;
  final ValueChanged<WorkspacePanelTab> onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final terminal = tab == WorkspacePanelTab.terminal;
    return Material(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: colors.surface,
            child: SizedBox(
              height: 36,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (_, bounds) => ListenableBuilder(
                          listenable: log,
                          builder: (_, _) => SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final item in WorkspacePanelTab.values)
                                  if (item != WorkspacePanelTab.debug ||
                                      debug != null)
                                    _tabButton(
                                      context,
                                      item,
                                      bounds.maxWidth < 390,
                                    ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: context.tr('Hide bottom panel'),
                      style: IconButton.styleFrom(
                        fixedSize: const Size.square(28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: onClose,
                      icon: const Icon(Icons.close_rounded, size: 16),
                    ),
                  ],
                ),
              ),
            ),
          ),

          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!terminal)
                  switch (tab) {
                    WorkspacePanelTab.warnings => IssueNavigator(
                      log: log,
                      onOpen: onOpenLocation,
                    ),
                    WorkspacePanelTab.output => output,
                    WorkspacePanelTab.debug => debug ?? output,
                    WorkspacePanelTab.dependencies => DependenciesPanel(
                      root: root,
                      flutter: flutter,
                      xcodeTarget: xcodeTarget,
                    ),
                    // The terminal is mounted once below to keep its shell alive.
                    WorkspacePanelTab.terminal => const SizedBox.shrink(),
                  },
                Visibility(
                  key: const ValueKey('workspace-panel-shell'),
                  visible: terminal,
                  maintainState: true,
                  child: WorkspaceTerminal(
                    key: ValueKey(root),
                    root: root,
                    active: visible && terminal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(
    BuildContext context,
    WorkspacePanelTab item,
    bool compact,
  ) {
    final colors = GlassPalette.of(context);
    final label = context.tr(item.label);
    final selected = item == tab;
    final count = item == WorkspacePanelTab.warnings ? log.issueCount : 0;
    return Semantics(
      selected: selected,
      child: Center(
        child: TextButton(
          key: ValueKey('workspace-panel-${item.name}'),
          style: studioTabStyle(colors, selected: selected, compact: compact),
          onPressed: () => onSelect(item),
          child: Tooltip(
            message: label,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (compact)
                  Icon(item.icon, size: 15)
                else
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                if (count > 0) ...[
                  const SizedBox(width: 5),
                  Text(
                    count > 99 ? '99+' : '$count',
                    style: TextStyle(
                      fontSize: 12,
                      color: log.errorCount > 0
                          ? Theme.of(context).colorScheme.error
                          : colors.accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
