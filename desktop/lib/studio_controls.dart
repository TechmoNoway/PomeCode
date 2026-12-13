import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';

/// The selected value stays readable when the menu is closed. The menu
/// may use a longer label, e.g. a runtime and UDID for duplicate iPhones.
class StudioSelector extends StatelessWidget {
  const StudioSelector({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.enabled,
    required this.items,
  });

  final String label, value;
  final IconData icon;
  final bool enabled;
  final PopupMenuItemBuilder<VoidCallback> items;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    return PopupMenuButton<VoidCallback>(
      enabled: enabled,
      position: PopupMenuPosition.under,
      tooltip: '${context.tr(label)} · $value',
      itemBuilder: items,
      onSelected: (select) => select(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            Icon(icon, size: 16, color: colors.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: enabled ? colors.ink : colors.muted,
                ),
              ),
            ),
            Icon(Icons.keyboard_arrow_down, size: 15, color: colors.muted),
          ],
        ),
      ),
    );
  }
}

class StudioDivider extends StatefulWidget {
  const StudioDivider({
    super.key,
    required this.vertical,
    this.showLine = true,
    required this.move,
  });
  final bool vertical, showLine;
  final ValueChanged<double> move;
  @override
  State<StudioDivider> createState() => _StudioDividerState();
}

class _StudioDividerState extends State<StudioDivider> {
  bool _hover = false, _focus = false, _drag = false;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final vertical = widget.vertical;
    final active = _hover || _focus || _drag;
    return Semantics(
      label: context.tr('Resize panel'),
      onIncrease: () => widget.move(12),
      onDecrease: () => widget.move(-12),
      child: CallbackShortcuts(
        bindings: {
          SingleActivator(
            vertical
                ? LogicalKeyboardKey.arrowLeft
                : LogicalKeyboardKey.arrowUp,
          ): () =>
              widget.move(-12),
          SingleActivator(
            vertical
                ? LogicalKeyboardKey.arrowRight
                : LogicalKeyboardKey.arrowDown,
          ): () =>
              widget.move(12),
        },
        child: FocusableActionDetector(
          mouseCursor: vertical
              ? SystemMouseCursors.resizeColumn
              : SystemMouseCursors.resizeRow,
          onShowHoverHighlight: (v) => setState(() => _hover = v),
          onShowFocusHighlight: (v) => setState(() => _focus = v),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: vertical
                ? (_) => setState(() => _drag = true)
                : null,
            onHorizontalDragUpdate: vertical
                ? (d) => widget.move(d.delta.dx)
                : null,
            onHorizontalDragEnd: vertical
                ? (_) => setState(() => _drag = false)
                : null,
            onHorizontalDragCancel: vertical
                ? () => setState(() => _drag = false)
                : null,
            onVerticalDragStart: vertical
                ? null
                : (_) => setState(() => _drag = true),
            onVerticalDragUpdate: vertical
                ? null
                : (d) => widget.move(d.delta.dy),
            onVerticalDragEnd: vertical
                ? null
                : (_) => setState(() => _drag = false),
            onVerticalDragCancel: vertical
                ? null
                : () => setState(() => _drag = false),
            child: SizedBox(
              width: vertical ? 5 : double.infinity,
              height: vertical ? double.infinity : 5,
              child: Center(
                child: ColoredBox(
                  color: active
                      ? colors.accent
                      : widget.showLine
                      ? colors.hairline
                      : Colors.transparent,
                  child: SizedBox(
                    width: vertical
                        ? active
                              ? 3
                              : 1
                        : double.infinity,
                    height: vertical
                        ? double.infinity
                        : active
                        ? 3
                        : 1,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

ButtonStyle studioTabStyle(
  GlassPalette colors, {
  required bool selected,
  bool compact = false,
}) => TextButton.styleFrom(
  foregroundColor: selected ? colors.ink : colors.muted,
  backgroundColor: selected ? colors.selection : null,
  minimumSize: const Size(0, 27),
  padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.standard,
);
