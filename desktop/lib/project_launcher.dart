import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'desktop_window.dart';
import 'language.dart';
import 'recent_projects.dart';

class ProjectLauncher extends StatelessWidget {
  const ProjectLauncher({
    super.key,
    required this.recent,
    required this.loadingRecents,
    required this.busy,
    this.acrylic = false,
    this.error,
    this.version,
    this.onCreate,
    this.onSetup,
    required this.onBrowse,
    this.onClone,
    required this.onOpenPath,
    required this.onOpenRecent,
    required this.onRemoveRecent,
  });

  final List<RecentProject> recent;
  final bool loadingRecents;
  final bool busy;
  final bool acrylic;
  final String? error;
  final String? version;
  final VoidCallback? onCreate;
  final VoidCallback? onSetup;
  final VoidCallback onBrowse;
  final VoidCallback? onClone;
  final ValueChanged<String> onOpenPath;
  final ValueChanged<RecentProject> onOpenRecent;
  final ValueChanged<RecentProject> onRemoveRecent;

  Future<void> _enterPath(BuildContext context) async {
    var path = '';
    final selection = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) {
          void submit() => Navigator.pop(dialog, path);
          return AlertDialog(
            scrollable: true,
            title: Text(context.tr('Enter folder path')),
            content: TextField(
              autofocus: true,
              decoration: InputDecoration(
                labelText: context.tr('Project folder'),
              ),
              onChanged: (value) => update(() => path = value.trim()),
              onSubmitted: (_) {
                if (path.isNotEmpty) submit();
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: Text(context.tr('Cancel')),
              ),
              FilledButton(
                onPressed: path.isEmpty ? null : submit,
                child: Text(context.tr('Open Project')),
              ),
            ],
          );
        },
      ),
    );
    if (context.mounted && selection != null) onOpenPath(selection);
  }

  Future<void> _menu(BuildContext context, Offset point) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final position = overlay.globalToLocal(point);
    final action = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        position & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          enabled: !busy,
          value: () => _enterPath(context),
          child: Text(context.tr('Enter folder path')),
        ),
        PopupMenuItem(
          value: () => DesktopWindow.showSettings(context),
          child: Text(context.tr('Settings')),
        ),
        PopupMenuItem(
          value: () => windowChannel.invokeMethod<void>('minimize'),
          child: Text(context.tr('Minimize')),
        ),
      ],
    );
    if (context.mounted) action?.call();
  }

  Widget _action(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback? callback,
  ) {
    final colors = GlassPalette.of(context);
    return TextButton(
      onPressed: busy ? null : callback,
      style: TextButton.styleFrom(
        backgroundColor: label == 'Open Existing Project…'
            ? colors.accent
            : colors.well,
        foregroundColor: label == 'Open Existing Project…'
            ? colors.onAccent
            : colors.ink,
        disabledForegroundColor: colors.muted,
        minimumSize: const Size(0, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 19),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              context.tr(label),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _identityAndActions(BuildContext context, {required bool narrow}) {
    final colors = GlassPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(top: narrow ? 45 : 16, bottom: narrow ? 20 : 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ExcludeSemantics(child: PomeMark(size: 108)),
          const SizedBox(height: 12),
          Text(
            'PomeCode',
            style: TextStyle(
              color: colors.ink,
              fontSize: 36,
              height: 1.2,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
            ),
          ),
          Text(
            version == null ? '' : '${context.tr('Version')} $version',
            style: TextStyle(color: colors.muted, fontSize: 13, height: 1.4),
          ),
          SizedBox(height: narrow ? 24 : 48),
          FractionallySizedBox(
            widthFactor: narrow ? 0.88 : 358 / 474,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _action(
                  context,
                  Icons.folder_open_outlined,
                  'Open Existing Project…',
                  onBrowse,
                ),
                const SizedBox(height: 7),
                _action(
                  context,
                  Icons.save_alt_outlined,
                  'Clone Git Repository…',
                  onClone,
                ),
                const SizedBox(height: 7),
                _action(
                  context,
                  Icons.add_box_outlined,
                  'Create New Project…',
                  onCreate,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _recentItem(BuildContext context, RecentProject project) {
    final colors = GlassPalette.of(context);
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: busy ? null : () => onOpenRecent(project),
            child: Tooltip(
              message: project.path,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      project.flutter ? Icons.flutter_dash : Icons.code_rounded,
                      color: colors.muted,
                      size: 20,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            project.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            project.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.muted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: context.tr('Remove from recent projects'),
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.close_rounded, color: colors.muted, size: 16),
          onPressed: busy ? null : () => onRemoveRecent(project),
        ),
      ],
    );
  }

  Widget _recents(BuildContext context, {required bool narrow}) {
    final colors = GlassPalette.of(context);
    return ColoredBox(
      color: acrylic
          ? colors.panelSolid.withValues(
              alpha: AppearancePreferences.of(context).panelOpacity / 200,
            )
          : colors.panelSolid,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final content = ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: bounds.hasBoundedHeight
                  ? bounds.maxHeight
                  : bounds.minHeight,
            ),
            child: LauncherDragBackground(
              child: recent.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          context.tr(
                            loadingRecents
                                ? 'Loading recent projects…'
                                : 'No Recent Projects',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.muted, fontSize: 13),
                        ),
                      ),
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(10, 28, 10, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                            child: Text(
                              context.tr('Recent Projects'),
                              style: TextStyle(
                                color: colors.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (final project in recent)
                            _recentItem(context, project),
                        ],
                      ),
                    ),
            ),
          );
          return narrow
              ? content
              : SingleChildScrollView(primary: false, child: content);
        },
      ),
    );
  }

  Widget _panes() => LayoutBuilder(
    builder: (context, size) {
      final narrow = size.maxWidth < 580;
      final colors = GlassPalette.of(context);
      final primary = ColoredBox(
        color: acrylic
            ? colors.surface.withValues(
                alpha: AppearancePreferences.of(context).panelOpacity / 100,
              )
            : colors.surface,
        child: LauncherDragBackground(
          child: Center(child: _identityAndActions(context, narrow: narrow)),
        ),
      );
      if (narrow) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: size.maxHeight),
            child: LauncherDragBackground(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  primary,
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 110),
                    child: _recents(context, narrow: true),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 474,
            child: LayoutBuilder(
              builder: (_, bounds) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: bounds.maxHeight),
                  child: primary,
                ),
              ),
            ),
          ),
          Expanded(flex: 288, child: _recents(context, narrow: false)),
        ],
      );
    },
  );

  Widget _errorBanner(BuildContext context, String message) => ColoredBox(
    color: Theme.of(context).colorScheme.errorContainer,
    child: SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Semantics(
          liveRegion: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 72),
            child: SingleChildScrollView(
              child: Text(
                context.message(message),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    void keyboardMenu() => _menu(
      context,
      (context.findRenderObject()! as RenderBox).localToGlobal(
        const Offset(22, 44),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
            DesktopWindow.showSettings(context),
        if (!busy)
          const SingleActivator(LogicalKeyboardKey.keyL, control: true): () =>
              _enterPath(context),
        const SingleActivator(LogicalKeyboardKey.contextMenu): keyboardMenu,
        const SingleActivator(LogicalKeyboardKey.f10, shift: true):
            keyboardMenu,
      },
      child: Focus(
        autofocus: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTapUp: (event) => _menu(context, event.globalPosition),
          child: Material(
            color: Colors.transparent,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    Expanded(child: _panes()),
                    if (error case final message?)
                      _errorBanner(context, message),
                    if (busy) const LinearProgressIndicator(minHeight: 2),
                  ],
                ),
                const Positioned(left: 0, top: 0, child: LauncherCloseButton()),
                if (onSetup != null)
                  Positioned(
                    left: 42,
                    top: 0,
                    child: TextButton.icon(
                      onPressed: busy ? null : onSetup,
                      icon: const Icon(Icons.tune, size: 16),
                      label: Text(context.tr('Setup')),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Let the foreground hit-test first so controls, even disabled ones, keep
// their full bounds. The native move starts only on exposed background.
class LauncherDragBackground extends StatelessWidget {
  const LauncherDragBackground({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      Positioned.fill(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (event.kind == PointerDeviceKind.mouse &&
                event.buttons == kPrimaryMouseButton) {
              windowChannel.invokeMethod<void>('dragLauncher');
            }
          },
        ),
      ),
      child,
    ],
  );
}

class LauncherCloseButton extends StatelessWidget {
  const LauncherCloseButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.tr('Close'),
    onPressed: () => windowChannel.invokeMethod<void>('close'),
    style: IconButton.styleFrom(
      fixedSize: const Size.square(42),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
    ),
    icon: const Icon(Icons.cancel, size: 16, color: Color(0xff666979)),
  );
}
