import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'settings_view.dart';

const windowChannel = MethodChannel('pomecode/window');

ThemeMode appearanceMode(Object? value) =>
    ThemeMode.values.asNameMap()[value] ?? ThemeMode.light;

class DesktopWindow extends StatefulWidget {
  const DesktopWindow({
    super.key,
    required this.navigator,
    required this.maximized,
    required this.maximizeHovered,
    required this.launcher,
    this.workspace = false,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigator;
  final bool maximized;
  final bool maximizeHovered;
  final bool launcher;
  final bool workspace;
  final Widget child;

  static void showSettings(BuildContext context) =>
      context.findAncestorStateOfType<_DesktopWindowState>()?._toggleSettings();

  static bool acrylicOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DesktopAcrylic>()?.enabled ??
      false;

  @override
  State<DesktopWindow> createState() => _DesktopWindowState();
}

class _DesktopAcrylic extends InheritedWidget {
  const _DesktopAcrylic({required this.enabled, required super.child});

  final bool enabled;

  @override
  bool updateShouldNotify(_DesktopAcrylic oldWidget) =>
      enabled != oldWidget.enabled;
}

class _DesktopWindowState extends State<DesktopWindow> {
  // The Windows hit test uses the same title bar and button dimensions.
  static const _height = 42.0;
  static const _buttonWidth = 44.0;
  RawDialogRoute<void>? _settings;
  bool _acrylic = false;
  (Brightness, bool)? _backdrop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final backdrop = (
      Theme.of(context).brightness,
      AppearancePreferences.of(context).acrylic,
    );
    if (_backdrop != backdrop) {
      _backdrop = backdrop;
      _updateBackdrop(backdrop);
    }
  }

  @override
  void didUpdateWidget(DesktopWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.launcher != oldWidget.launcher) {
      windowChannel.invokeMethod<void>('setLauncherMode', widget.launcher);
    }
  }

  Future<void> _updateBackdrop((Brightness, bool) backdrop) async {
    final enabled =
        await windowChannel.invokeMethod<bool>('configureBackdrop', [
          backdrop.$1 == Brightness.dark,
          backdrop.$2,
        ]) ??
        false;
    if (mounted && _backdrop == backdrop && enabled != _acrylic) {
      setState(() => _acrylic = enabled);
    }
  }

  Future<void> _toggleSettings() async {
    final navigator = widget.navigator.currentState!;
    final open = _settings;
    if (open != null) {
      if (open.isCurrent) navigator.pop();
      return;
    }
    final route = RawDialogRoute<void>(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: const Color(0x880b0b0d),
      requestFocus: true,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      transitionDuration: motionDuration(context, 200),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final eased = animation.drive(CurveTween(curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: eased,
          child: ScaleTransition(
            scale: Tween(begin: 0.975, end: 1.0).animate(eased),
            child: child,
          ),
        );
      },
      pageBuilder: (context, animation, secondaryAnimation) => SettingsView(
        save: (method, value) =>
            windowChannel.invokeMethod<void>(method, value),
      ),
    );
    setState(() => _settings = route);
    await navigator.push(route);
    await route.completed;
    if (mounted) {
      AppearancePreferences.of(context).clearPreview();
      setState(() => _settings = null);
    }
  }

  Widget _button({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    Color? highlight,
    bool hovered = false,
  }) => SizedBox(
    width: _buttonWidth,
    height: _height,
    child: IconButton(
      tooltip: label,
      onPressed: onPressed,
      icon: Icon(icon, size: 17),
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(),
        backgroundColor: hovered ? highlight : null,
        overlayColor: highlight,
      ),
    ),
  );

  List<Widget> _captionButtons(GlassPalette palette) => [
    _button(
      icon: Icons.settings_outlined,
      label: context.tr('Settings'),
      highlight: palette.well,
      hovered: _settings != null,
      onPressed: _toggleSettings,
    ),
    _button(
      icon: Icons.remove_rounded,
      label: context.tr('Minimize'),
      onPressed: () => windowChannel.invokeMethod<void>('minimize'),
    ),
    _button(
      icon: widget.maximized
          ? Icons.filter_none_rounded
          : Icons.crop_square_rounded,
      label: context.tr(widget.maximized ? 'Restore' : 'Maximize'),
      onPressed: () => windowChannel.invokeMethod<void>('toggleMaximize'),
      highlight: palette.well,
      hovered: widget.maximizeHovered,
    ),
    _button(
      icon: Icons.close_rounded,
      label: context.tr('Close'),
      onPressed: () => windowChannel.invokeMethod<void>('close'),
      highlight: Theme.of(context).colorScheme.error,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = GlassPalette.of(context);
    return WorkspaceBackdrop(
      acrylic: _acrylic,
      launcher: widget.launcher,
      child: widget.workspace
          ? _DesktopAcrylic(enabled: _acrylic, child: widget.child)
          : Column(
              children: [
                if (!widget.launcher)
                  Material(
                    color: palette.toolbar,
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: palette.hairline),
                        ),
                      ),
                      child: SizedBox(
                        height: _height,
                        child: Row(
                          children: [
                            const SizedBox(width: 12),
                            const PomeMark(size: 22),
                            const Spacer(),
                            ..._captionButtons(palette),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: _DesktopAcrylic(
                    enabled: _acrylic,
                    child: widget.child,
                  ),
                ),
              ],
            ),
    );
  }
}

class WorkspaceWindowControls extends StatelessWidget {
  const WorkspaceWindowControls({
    super.key,
    required this.maximized,
    required this.maximizeHovered,
  });

  final bool maximized;
  final bool maximizeHovered;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      ('Close', Icons.close_rounded, const Color(0xfffa615b), 'close'),
      (
        maximized ? 'Restore' : 'Maximize',
        maximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
        const Color(0xfff7c451),
        'toggleMaximize',
      ),
      ('Minimize', Icons.remove_rounded, const Color(0xff39c763), 'minimize'),
    ];
    // Match the leading inset and slot width in CaptionHitTest.
    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (label, icon, color, method) in buttons)
            IconButton(
              tooltip: context.tr(label),
              style: ButtonStyle(
                fixedSize: const WidgetStatePropertyAll(Size(22, 28)),
                minimumSize: const WidgetStatePropertyAll(Size.zero),
                padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: WidgetStateProperty.resolveWith((states) {
                  return states.contains(WidgetState.hovered) ||
                          states.contains(WidgetState.focused) ||
                          (method == 'toggleMaximize' && maximizeHovered)
                      ? const Color(0xff191919)
                      : Colors.transparent;
                }),
              ),
              onPressed: () => windowChannel.invokeMethod<void>(method),
              icon: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(icon, size: 9),
              ),
            ),
        ],
      ),
    );
  }
}
