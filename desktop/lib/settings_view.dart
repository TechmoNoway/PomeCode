import 'dart:ui' show FontFeature, SemanticsRole;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'language.dart';
import 'macos_connection.dart';

enum _Section { appearance, language, connection }

class SettingsView extends StatefulWidget {
  const SettingsView({super.key, required this.save, this.connection = false});

  final bool connection;

  final Future<void> Function(String method, String value) save;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late _Section _section = widget.connection
      ? _Section.connection
      : _Section.appearance;
  bool _saving = false;
  bool _saveFailed = false;

  Future<void> _save(String method, String value) async {
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.save(method, value);
    } on PlatformException {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _navigation(bool compact, GlassPalette colors) => ColoredBox(
    color: colors.panelSolid,
    child: Padding(
      padding: EdgeInsets.all(compact ? 9 : 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 6, 16),
              child: Row(
                children: [
                  const PomeMark(size: 20),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(context.tr('Settings'), style: sectionTitle),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          for (final (section, icon, label) in const [
            (_Section.appearance, Icons.palette_outlined, 'Appearance'),
            (_Section.language, Icons.translate_rounded, 'Language'),
            (
              _Section.connection,
              Icons.desktop_windows_outlined,
              'macOS Connection',
            ),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Semantics(
                selected: _section == section,
                child: Tooltip(
                  message: context.tr(label),
                  child: TextButton(
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 12 : 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      foregroundColor: _section == section
                          ? colors.accent
                          : colors.muted,
                      backgroundColor: _section == section
                          ? (Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xff2c2c2c)
                                : colors.accent.withValues(alpha: 0.13))
                          : null,
                      minimumSize: const Size(0, 42),
                    ),
                    onPressed: () => setState(() {
                      _section = section;
                      _saveFailed = false;
                    }),
                    child: Row(
                      children: [
                        Icon(icon, size: 19),
                        if (!compact) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              context.tr(label),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _colorMode() => LayoutBuilder(
    builder: (context, size) {
      final appearance = AppearancePreferences.of(context).mode;
      final label = _SettingLabel(
        context.tr('Color mode'),
        context.tr('Use the Windows setting, or choose Light or Dark.'),
      );
      final cards = Wrap(
        spacing: 10,
        runSpacing: 9,
        children: [
          for (final (mode, label) in const [
            (ThemeMode.system, 'System'),
            (ThemeMode.light, 'Light'),
            (ThemeMode.dark, 'Dark'),
          ])
            _ThemeCard(
              mode: mode,
              label: context.tr(label),
              selected: appearance == mode,
              onPressed: _saving || appearance == mode
                  ? null
                  : () => _save('setAppearance', mode.name),
            ),
        ],
      );
      if (size.maxWidth < 540) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [label, const SizedBox(height: 18), cards],
        );
      }
      return Row(
        children: [
          Expanded(child: label),
          const SizedBox(width: 20),
          cards,
        ],
      );
    },
  );

  Widget _language(GlassPalette colors) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _SettingLabel(
        context.tr('App language'),
        context.tr('Choose the language used across PomeCode.'),
      ),
      const SizedBox(height: 16),
      for (final (code, label) in const [
        ('en', 'English'),
        ('vi', 'Tiếng Việt'),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Semantics(
            selected: Localizations.localeOf(context).languageCode == code,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 46),
                side: BorderSide(
                  color: Localizations.localeOf(context).languageCode == code
                      ? colors.accent
                      : colors.hairline,
                ),
              ),
              onPressed:
                  _saving ||
                      Localizations.localeOf(context).languageCode == code
                  ? null
                  : () => _save('setLanguage', code),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: TextStyle(color: colors.ink)),
                  ),
                  if (Localizations.localeOf(context).languageCode == code)
                    Icon(Icons.check_rounded, color: colors.accent, size: 18),
                ],
              ),
            ),
          ),
        ),
    ],
  );

  Widget _glassSlider(GlassLevel level, String label) {
    final prefs = AppearancePreferences.of(context);
    final title = context.tr(label);
    final value = level == GlassLevel.transparency
        ? prefs.transparency
        : prefs.panelOpacity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text(
              '$value%',
              style: TextStyle(
                color: GlassPalette.of(context).muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        Semantics(
          label: title,
          child: Slider(
            value: value.toDouble(),
            max: 100,
            divisions: 100,
            semanticFormatterCallback: (v) => '${v.round()}%',
            onChanged: prefs.acrylic
                ? (v) => prefs.previewLevel(level, v.round())
                : null,
            onChangeEnd: prefs.acrylic
                ? (v) async {
                    try {
                      await prefs.saveLevel(level, v.round());
                      if (mounted && _saveFailed) {
                        setState(() => _saveFailed = false);
                      }
                    } on PlatformException {
                      if (mounted) setState(() => _saveFailed = true);
                    }
                  }
                : null,
          ),
        ),
      ],
    );
  }

  Widget _appearance(GlassPalette colors) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _colorMode(),
      const SizedBox(height: 20),
      const Divider(height: 1),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Acrylic', style: sectionTitle),
        subtitle: Text(
          context.tr('Let background colors show through frosted glass.'),
          style: TextStyle(color: colors.muted, height: 1.4),
        ),
        value: AppearancePreferences.of(context).acrylic,
        onChanged: _saving
            ? null
            : (value) => _save('setMaterial', value ? 'acrylic' : 'solid'),
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, size) {
          final adjustments = Column(
            children: [
              _glassSlider(GlassLevel.transparency, 'Acrylic transparency'),
              _glassSlider(GlassLevel.panelOpacity, 'Panel opacity'),
            ],
          );
          if (size.maxWidth < 450) return adjustments;
          return Row(
            children: [
              const SizedBox(width: 142, height: 108, child: _GlassSample()),
              const SizedBox(width: 22),
              Expanded(child: adjustments),
            ],
          );
        },
      ),
      const Divider(height: 24),
      CheckboxListTile(
        key: const ValueKey('windows-controls'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.trailing,
        title: Text(context.tr('Windows-style controls'), style: sectionTitle),
        subtitle: Text(
          context.tr('Replace the three colored buttons in the workspace.'),
          style: TextStyle(color: colors.muted),
        ),
        value: AppearancePreferences.of(context).windowsControls,
        onChanged: _saving
            ? null
            : (value) => _save(
                'setWindowControls',
                value == true ? 'windows' : 'lights',
              ),
      ),
    ],
  );

  Widget _sectionBody(bool compact, GlassPalette colors) {
    final (title, content) = switch (_section) {
      _Section.appearance => ('Appearance', _appearance(colors)),
      _Section.language => ('Language', _language(colors)),
      _Section.connection => ('macOS Connection', const MacOSConnection()),
    };
    return TweenAnimationBuilder<double>(
      key: ValueKey(_section),
      tween: Tween(begin: 0, end: 1),
      duration: motionDuration(context, 150),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, (1 - value) * 5),
          child: child,
        ),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          compact ? 14 : 36,
          0,
          compact ? 14 : 36,
          24,
        ),
        children: [
          Text(
            context.tr(title),
            style: TextStyle(
              fontSize: compact ? 24 : 30,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 20),
          const Divider(height: 1),
          const SizedBox(height: 20),
          content,
          if (_saveFailed)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                context.tr('Could not save the preference.'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dialog(bool compact) {
    final colors = GlassPalette.of(context);
    return BackdropGroup(
      child: GlassPanel(
        dialog: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: compact ? 62 : 184,
              child: _navigation(compact, colors),
            ),
            VerticalDivider(width: 1, color: colors.hairline),
            Expanded(
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 4, 6, 0),
                      child: IconButton(
                        tooltip: context.tr('Close settings'),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ),
                  ),
                  Expanded(child: _sectionBody(compact, colors)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final compact = size.maxWidth < 720;
      return Center(
        child: Padding(
          padding: EdgeInsets.all(compact ? 10 : 32),
          child: SizedBox(
            width: compact
                ? size.maxWidth
                : (size.maxWidth * 0.84).clamp(640.0, 1200.0),
            height: size.maxHeight < 500
                ? size.maxHeight
                : (size.maxHeight * 0.84).clamp(440.0, 760.0),
            child: Semantics(
              role: SemanticsRole.dialog,
              namesRoute: true,
              label: context.tr('Settings'),
              child: _dialog(compact),
            ),
          ),
        ),
      );
    },
  );
}

class _GlassSample extends StatelessWidget {
  const _GlassSample();

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [Color(0xff689aaf), Color(0xffa9bcb1), Color(0xffdcad80)],
        ),
      ),
      child: WorkspaceBackdrop(
        acrylic: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 23),
          child: GlassPanel(
            child: Center(
              child: Text(
                context.tr('Glass sample'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _SettingLabel extends StatelessWidget {
  const _SettingLabel(this.title, this.description);

  final String title, description;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: sectionTitle),
      const SizedBox(height: 6),
      Text(
        description,
        style: TextStyle(color: GlassPalette.of(context).muted, height: 1.4),
      ),
    ],
  );
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.mode,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final ThemeMode mode;
  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.all(6),
          side: BorderSide(
            color: selected ? colors.accent : colors.hairline,
            width: selected ? 2 : 1,
          ),
        ),
        child: SizedBox(
          width: 84,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: SizedBox(
                      height: 53,
                      child: Row(
                        children: [
                          if (mode != ThemeMode.dark)
                            const Expanded(child: _ThemePreview(dark: false)),
                          if (mode != ThemeMode.light)
                            const Expanded(child: _ThemePreview(dark: true)),
                        ],
                      ),
                    ),
                  ),
                  if (selected)
                    Positioned(
                      top: 3,
                      right: 3,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.check_rounded,
                            size: 12,
                            color: colors.onAccent,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: TextStyle(color: colors.ink, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final colors = dark
        ? const GlassPalette.dark()
        : const GlassPalette.light();
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [colors.haze, colors.backdrop, colors.glow],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 6, 5, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 15,
              height: 3,
              decoration: BoxDecoration(
                color: colors.muted,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: _PreviewPanel(
                      color: colors.panel,
                      lines: [colors.muted, colors.accent],
                    ),
                  ),
                  const SizedBox(width: 3),
                  Expanded(
                    flex: 2,
                    child: _PreviewPanel(
                      color: dark
                          ? const Color(0xff171717)
                          : const Color(0xff2d222f),
                      lines: [colors.accent, colors.muted, colors.muted],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({required this.color, required this.lines});

  final Color color;
  final List<Color> lines;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
    padding: const EdgeInsets.all(3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in lines)
          Container(
            height: 2,
            color: line,
            margin: const EdgeInsets.only(bottom: 3),
          ),
      ],
    ),
  );
}
