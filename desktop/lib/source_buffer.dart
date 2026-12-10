import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

class SourceBuffer extends TextEditingController {
  SourceBuffer(String text, this.highlight) : super(text: text);
  final bool highlight;
  static final _tokens = RegExp(
    r'//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\\n])*"|\b(?:import|struct|class|enum|actor|extension|protocol|func|var|let|some|return|if|else|guard|switch|case|default|for|while|in|init|private|public|static|async|await|throws|try|override|final|const|void|extends|with|new|true|false|nil|null)\b|[@#]\w+|\b[A-Z][a-zA-Z0-9_]*\b|\b\d+(?:\.\d+)?\b',
  );
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!highlight ||
        withComposing &&
            value.isComposingRangeValid &&
            !value.composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final source = text;
    final spans = <TextSpan>[];
    int end = 0;
    for (final token in _tokens.allMatches(source)) {
      if (token.start > end) {
        spans.add(TextSpan(text: source.substring(end, token.start)));
      }
      final word = token[0]!;
      final first = word.codeUnitAt(0);
      final color = word.startsWith('/')
          ? (dark ? 0xff899287 : 0xff60715a)
          : word.startsWith('"')
          ? (dark ? 0xffff8279 : 0xffaa3038)
          : first >= 65 && first <= 90
          ? (dark ? 0xff8ed6dc : 0xff006f77)
          : first >= 48 && first <= 57
          ? (dark ? 0xffdbc780 : 0xff826500)
          : (dark ? 0xffe888c4 : 0xffa12882);
      spans.add(
        TextSpan(
          text: word,
          style: TextStyle(color: Color(color)),
        ),
      );
      end = token.end;
    }
    if (end < source.length) spans.add(TextSpan(text: source.substring(end)));
    return TextSpan(style: style, children: spans);
  }
}

class SourceLineNumbers extends CustomPainter {
  SourceLineNumbers(
    this.text,
    this.editable,
    this.color,
    ScrollController scroll,
    this.breakpoints, {
    this.errorLines = const {},
    this.errorColor = Colors.red,
  }) : starts = [0, ...RegExp('\n').allMatches(text).map((m) => m.end)],
       super(repaint: scroll);
  final String text;
  final List<int> starts;
  final RenderEditable? Function() editable;
  final Color color;
  final Set<int> breakpoints;
  final Set<int> errorLines;
  final Color errorColor;

  int? lineAt(double y) {
    final render = editable();
    if (render == null || !render.hasSize) return null;
    final offset = render
        .getPositionForPoint(render.localToGlobal(Offset(0, y)))
        .offset;
    return 1 +
        '\n'.allMatches(text.substring(0, offset.clamp(0, text.length))).length;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final render = editable();
    if (render == null || !render.hasSize) return;
    double top(int i) =>
        render.getLocalRectForCaret(TextPosition(offset: starts[i])).top;
    int low = 0, high = starts.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (top(mid) + render.preferredLineHeight < 0) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var i = low; i < starts.length; i++) {
      final y = top(i);
      if (y >= size.height) break;
      if (errorLines.contains(i + 1)) {
        const icon = Icons.error_outline_rounded;
        final marker = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(icon.codePoint),
            style: TextStyle(
              color: errorColor,
              fontSize: 14,
              fontFamily: icon.fontFamily,
              package: icon.fontPackage,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        marker.paint(
          canvas,
          Offset(5, y + (render.preferredLineHeight - marker.height) / 2),
        );
        marker.dispose();
      }
      if (breakpoints.contains(i + 1)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              errorLines.contains(i + 1) ? 21 : 2,
              y + 2,
              size.width - (errorLines.contains(i + 1) ? 23 : 4),
              render.preferredLineHeight - 4,
            ),
            const Radius.circular(3),
          ),
          Paint()..color = const Color(0xff2677bd),
        );
      }
      final label = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: TextStyle(
            color: breakpoints.contains(i + 1) ? Colors.white : color,
            fontFamily: 'Consolas',
            fontSize: 11,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(
        canvas,
        Offset(
          size.width - label.width - 7,
          y + (render.preferredLineHeight - label.height) / 2,
        ),
      );
      label.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SourceLineNumbers old) => true;
}
