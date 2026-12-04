import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';

class SchemePicker extends StatelessWidget {
  const SchemePicker({
    super.key,
    required this.schemes,
    required this.selected,
    required this.flutter,
    required this.loading,
    required this.onChanged,
  });

  final List<String> schemes;
  final String? selected;
  final bool flutter;
  final bool loading;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final selection = selected?.isNotEmpty == true
        ? selected
        : flutter
        ? ''
        : null;
    final options = <String>{
      if (flutter) '',
      ...schemes.where((name) => name.isNotEmpty),
      ?selection,
    };
    final change = onChanged;
    final label = context.tr('Build scheme');
    final loadingLabel = context.tr('Loading schemes…');

    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: loading ? '$label. $loadingLabel' : label,
        liveRegion: loading,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.field,
            border: Border.all(color: colors.hairline),
            borderRadius: BorderRadius.circular(10),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: selection,
              borderRadius: BorderRadius.circular(10),
              isExpanded: true,
              isDense: true,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              icon: loading
                  ? const ExcludeSemantics(
                      child: SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.ink, fontSize: 13),
              hint: Text(
                loading ? loadingLabel : context.tr('Choose a scheme'),
                style: TextStyle(color: colors.muted),
                overflow: TextOverflow.ellipsis,
              ),
              items: [
                for (final name in options)
                  DropdownMenuItem(
                    value: name,
                    child: Text(
                      name.isEmpty ? context.tr('Flutter default') : name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: loading || change == null
                  ? null
                  : (name) {
                      if (name != null) change(name);
                    },
            ),
          ),
        ),
      ),
    );
  }
}
