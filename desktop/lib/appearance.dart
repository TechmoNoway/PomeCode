import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

enum GlassLevel {
  transparency('setTransparency', 60),
  panelOpacity('setPanelOpacity', 70);

  const GlassLevel(this.method, this.initial);
  final String method;
  final int initial;

  int read(Object? value) =>
      value is int && value >= 0 && value <= 100 ? value : initial;
}

class AppearancePreferences extends InheritedWidget {
  const AppearancePreferences({
    super.key,
    required this.mode,
    required this.acrylic,
    required this.transparency,
    required this.panelOpacity,
    required this.previewLevel,
    required this.saveLevel,
    required this.clearPreview,
    required super.child,
  });

  final ThemeMode mode;
  final bool acrylic;
  final int transparency, panelOpacity;
  final void Function(GlassLevel, int) previewLevel;
  final Future<void> Function(GlassLevel, int) saveLevel;
  final VoidCallback clearPreview;

  static AppearancePreferences of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearancePreferences>()!;

  @override
  bool updateShouldNotify(AppearancePreferences oldWidget) =>
      mode != oldWidget.mode ||
      acrylic != oldWidget.acrylic ||
      transparency != oldWidget.transparency ||
      panelOpacity != oldWidget.panelOpacity;
}

Duration motionDuration(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

class GlassPalette {
  const GlassPalette.light()
    : accent = const Color(0xffa63256),
      onAccent = Colors.white,
      ink = const Color(0xff332630),
      muted = const Color(0xff695862),
      toolbar = const Color(0xfff6f6f6),
      panelSolid = const Color(0xffededed),
      surface = const Color(0xfffff9f6),
      panel = const Color(0xbafffaf7),
      border = const Color(0xe8ffffff),
      hairline = const Color(0x345d4256),
      field = const Color(0xccfffcfa),
      well = const Color(0x1366445c),
      success = const Color(0xff266953),
      shadow = const Color(0xff573343),
      backdrop = const Color(0xfff2e9e4),
      glow = const Color(0xffefb69e),
      haze = const Color(0xffc2a6c8);

  const GlassPalette.dark()
    : accent = const Color(0xffe6e5e2),
      onAccent = const Color(0xff202020),
      ink = const Color(0xfff0efed),
      muted = const Color(0xffaaa9a6),
      toolbar = const Color(0xff242424),
      panelSolid = const Color(0xff202020),
      surface = const Color(0xff191919),
      panel = const Color(0xcd202020),
      border = const Color(0x29ffffff),
      hairline = const Color(0x1affffff),
      field = const Color(0xca272727),
      well = const Color(0x0affffff),
      success = const Color(0xff85b99e),
      shadow = Colors.black,
      backdrop = const Color(0xff191919),
      glow = const Color(0xff252525),
      haze = const Color(0xff202020);

  const GlassPalette.midnight()
    : accent = const Color(0xffeeeef0),
      onAccent = const Color(0xff181819),
      ink = const Color(0xffeeeff1),
      muted = const Color(0xffa5a5aa),
      toolbar = const Color(0xff0f0f10),
      panelSolid = const Color(0xff1c1c1e),
      surface = const Color(0xff151516),
      panel = const Color(0xff151516),
      border = const Color(0xff303033),
      hairline = const Color(0xff2a2a2c),
      field = const Color(0xff202022),
      well = const Color(0xff28282b),
      success = const Color(0xff74d4be),
      shadow = Colors.black,
      backdrop = const Color(0xff0f0f10),
      glow = const Color(0xff0f0f10),
      haze = const Color(0xff0f0f10);

  static GlassPalette of(BuildContext context) =>
      Theme.of(context).extension<_WorkspacePalette>()?.colors ??
      (Theme.of(context).brightness == Brightness.dark
          ? const GlassPalette.dark()
          : const GlassPalette.light());

  final Color accent, onAccent, ink, muted, surface, panel, border, hairline;
  final Color field, well, success, shadow;
  final Color backdrop, glow, haze;
  final Color toolbar, panelSolid;
}

class _WorkspacePalette extends ThemeExtension<_WorkspacePalette> {
  const _WorkspacePalette(this.colors);

  final GlassPalette colors;

  @override
  _WorkspacePalette copyWith() => this;

  @override
  _WorkspacePalette lerp(_WorkspacePalette? other, double t) => this;
}

class PomeMark extends StatelessWidget {
  const PomeMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/launcher-icon.png',
    width: size,
    height: size,
    semanticLabel: 'PomeCode',
    filterQuality: FilterQuality.medium,
  );
}

/// The tint sits over the system material. Opaque paint provides the same
/// contrast when the platform cannot supply a desktop backdrop.
class WorkspaceBackdrop extends StatelessWidget {
  const WorkspaceBackdrop({
    super.key,
    required this.child,
    this.acrylic = false,
    this.launcher = false,
  });

  final Widget child;
  final bool acrylic;
  final bool launcher;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final prefs = AppearancePreferences.of(context);
    final glass = prefs.acrylic;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final neutral = dark ? colors.backdrop : const Color(0xffefefed);
    final tint = glass
        ? neutral.withValues(alpha: acrylic ? 1 - prefs.transparency / 100 : 1)
        : colors.backdrop;
    if (launcher) {
      // The host window and its blur surface share this 20-DIP outline.
      const corners = BorderRadius.all(Radius.circular(20));
      return ClipRRect(
        borderRadius: corners,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: corners,
            border: Border.all(color: const Color(0x28ffffff), width: 1),
          ),
          child: ColoredBox(
            color: colors.toolbar.withValues(
              alpha: glass && acrylic ? 1 - prefs.transparency / 100 : 1,
            ),
            child: BackdropGroup(child: child),
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.85, -1.05),
          radius: 1.35,
          colors: [
            Color.alphaBlend(
              colors.glow.withValues(alpha: glass ? 0.10 * tint.a : 0.8),
              tint,
            ),
            tint,
          ],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.87, 0.75),
            radius: 1.15,
            colors: [
              colors.haze.withValues(alpha: glass ? 0.10 * tint.a : 0.72),
              colors.haze.withValues(alpha: 0),
            ],
          ),
        ),
        child: BackdropGroup(child: child),
      ),
    );
  }
}

const sectionTitle = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.15,
);

ThemeData workspaceTheme(Brightness brightness, {bool midnight = false}) {
  final dark = brightness == Brightness.dark;
  final colors = !dark
      ? const GlassPalette.light()
      : midnight
      ? const GlassPalette.midnight()
      : const GlassPalette.dark();
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: colors.hairline),
  );
  final theme = ThemeData(
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: colors.accent,
          brightness: brightness,
          dynamicSchemeVariant: dark
              ? DynamicSchemeVariant.monochrome
              : DynamicSchemeVariant.tonalSpot,
        ).copyWith(
          primary: colors.accent,
          onPrimary: colors.onAccent,
          surface: colors.surface,
          onSurface: colors.ink,
          onSurfaceVariant: colors.muted,
          error: midnight ? const Color(0xffe47f85) : null,
        ),
    extensions: [if (midnight) _WorkspacePalette(colors)],
    scaffoldBackgroundColor: colors.backdrop,
    focusColor: colors.accent.withValues(alpha: 0.22),
    fontFamily: 'Segoe UI',
    fontFamilyFallback: const ['Arial'],
    dividerTheme: DividerThemeData(color: colors.hairline, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.field,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      disabledBorder: fieldBorder,
      focusedBorder: fieldBorder.copyWith(
        borderSide: BorderSide(
          color: dark ? const Color(0xff2383e2) : colors.accent,
          width: 1.5,
        ),
      ),
      hintStyle: TextStyle(color: colors.muted, fontSize: 13),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: shape,
        minimumSize: const Size(0, 44),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        foregroundColor: colors.ink,
        backgroundColor: colors.field,
        side: BorderSide(color: colors.hairline),
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: colors.muted, shape: shape),
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.apply(
      bodyColor: colors.ink,
      displayColor: colors.ink,
    ),
  );
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.dialog = false});

  static const _radius = BorderRadius.all(Radius.circular(20));
  static final _frost = ui.ImageFilter.blur(sigmaX: 32, sigmaY: 32);
  final Widget child;
  final bool dialog;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final prefs = AppearancePreferences.of(context);
    final acrylic = prefs.acrylic;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final neutral = dark
        ? (dialog ? colors.surface : const Color(0xff202020))
        : const Color(0xfffafaf8);
    final surface = acrylic
        ? neutral.withValues(alpha: prefs.panelOpacity / 100)
        : (dialog
              ? colors.surface
              : Color.alphaBlend(colors.panel, colors.backdrop));
    final panel = ClipRRect(
      borderRadius: _radius,
      child: BackdropFilter.grouped(
        enabled: acrylic,
        filter: _frost,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: _radius,
            border: Border.all(color: colors.border),
          ),
          child: Material(color: surface, child: child),
        ),
      ),
    );
    if (!dialog) return panel;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _radius,
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.15),
            blurRadius: 24,
            blurStyle: BlurStyle.outer,
            offset: const Offset(0, 9),
          ),
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.08),
            blurStyle: BlurStyle.outer,
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: panel,
    );
  }
}

class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.prominent = false, this.size});

  final IconData icon;
  final bool prominent;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final colors = GlassPalette.of(context);
    final extent = size ?? (prominent ? 38.0 : 30.0);
    return Container(
      width: extent,
      height: extent,
      decoration: BoxDecoration(
        color: prominent ? null : colors.accent.withValues(alpha: 0.12),
        gradient: prominent
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: Theme.of(context).brightness == Brightness.dark
                    ? const [Color(0xff555554), Color(0xff30302f)]
                    : const [Color(0xffc65772), Color(0xff8c2b50)],
              )
            : null,
        borderRadius: BorderRadius.circular(extent * 0.28),
        boxShadow: prominent
            ? [
                BoxShadow(
                  color: colors.shadow.withValues(alpha: 0.25),
                  blurRadius: 9,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Icon(
        icon,
        size: extent * 0.57,
        color: prominent ? Colors.white : colors.accent,
      ),
    );
  }
}
