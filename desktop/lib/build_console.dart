import 'package:material_ui/material_ui.dart';

import 'language.dart';

class BuildConsole extends StatelessWidget {
  const BuildConsole({super.key, required this.lines, required this.scroll});

  final List<String> lines;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: ColoredBox(
        color: dark ? const Color(0xff161616) : const Color(0xff261e2a),
        child: lines.isEmpty
            ? _ConsoleStandby(dark: dark)
            : Scrollbar(
                controller: scroll,
                child: SingleChildScrollView(
                  controller: scroll,
                  padding: const EdgeInsets.all(18),
                  child: SelectableText(
                    lines.join('\n'),
                    style: TextStyle(
                      color: dark
                          ? const Color(0xfff0efed)
                          : const Color(0xfff4e9ee),
                      fontFamily: 'Consolas',
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _ConsoleStandby extends StatelessWidget {
  const _ConsoleStandby({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: RadialGradient(
        center: const Alignment(0, -0.12),
        radius: 0.83,
        colors: dark
            ? const [Color(0xff292929), Color(0xff1c1c1c), Color(0xff161616)]
            : const [Color(0xff4e3245), Color(0xff2d222f), Color(0xff231e28)],
      ),
    ),
    child: CustomPaint(
      painter: _ConsoleGrid(
        dark ? const Color(0x20ffffff) : const Color(0x24ebc3d2),
      ),
      child: LayoutBuilder(
        builder: (context, size) => Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (size.maxHeight >= 174 && size.maxWidth >= 190) ...[
                  SizedBox(
                    width: 180,
                    height: 134,
                    child: CustomPaint(painter: _DeviceLayers(dark: dark)),
                  ),
                  const SizedBox(height: 10),
                ],
                Text(
                  context.tr('Build logs will appear here.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: dark
                        ? const Color(0xffb9b8b5)
                        : const Color(0xffe0cdd8),
                    fontSize: 13,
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

class _ConsoleGrid extends CustomPainter {
  const _ConsoleGrid(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = color;
    for (double y = 12; y < size.height; y += 18) {
      for (double x = 12; x < size.width; x += 18) {
        canvas.drawCircle(Offset(x, y), 0.75, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_ConsoleGrid oldDelegate) => color != oldDelegate.color;
}

// Three rounded device planes share a projection so their edges line up.
class _DeviceLayers extends CustomPainter {
  const _DeviceLayers({required this.dark});
  final bool dark;

  static final _silhouette = RRect.fromRectAndRadius(
    const Rect.fromLTWH(-35, -61, 70, 122),
    const Radius.circular(12),
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, 42);
    final surfaces = dark
        ? const [
            (44.0, Color(0xff393939), Color(0xff222222), Color(0xff5d5c5b)),
            (24.0, Color(0xff646361), Color(0xff373737), Color(0xff989794)),
            (0.0, Color(0xffcecdca), Color(0xff777674), Color(0xffe5e4e1)),
          ]
        : const [
            (44.0, Color(0xff584054), Color(0xff382c3e), Color(0xff967287)),
            (24.0, Color(0xff936079), Color(0xff50384e), Color(0xffc68ea7)),
            (0.0, Color(0xffefa8a8), Color(0xff975275), Color(0xffffd4ca)),
          ];
    for (final (drop, highlight, shade, edge) in surfaces) {
      canvas.save();
      canvas.translate(0, drop);
      canvas.scale(1.12, 0.55);
      canvas.rotate(0.91);
      canvas.drawRRect(
        _silhouette,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [highlight, shade],
          ).createShader(_silhouette.outerRect),
      );
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = edge;
      canvas.drawRRect(_silhouette, stroke);
      if (drop == 0) {
        final ink = Paint()
          ..color = dark ? const Color(0xff202020) : const Color(0xff42293e);
        canvas.drawRRect(_silhouette.deflate(4.5), ink);
        canvas.drawRRect(
          RRect.fromLTRBR(-8, -52, 8, -49, const Radius.circular(2)),
          stroke..style = PaintingStyle.fill,
        );
        stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawPath(
          Path()
            ..moveTo(-12, -7)
            ..lineTo(-5, 0)
            ..lineTo(-12, 7),
          stroke,
        );
        canvas.drawLine(const Offset(1, 7), const Offset(12, 7), stroke);
        canvas.drawLine(
          const Offset(-8, 50),
          const Offset(8, 50),
          stroke..strokeWidth = 2,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DeviceLayers oldDelegate) => dark != oldDelegate.dark;
}
