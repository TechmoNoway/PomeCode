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
          ? (dark ? 0xff909198 : 0xff67686e)
          : word.startsWith('"')
          ? (dark ? 0xfff0b49c : 0xffa43c22)
          : first >= 65 && first <= 90
          ? (dark ? 0xff89cdc6 : 0xff056a70)
          : first >= 48 && first <= 57
          ? (dark ? 0xfff3ca90 : 0xff944900)
          : (dark ? 0xffd3a6fd : 0xff8539a9);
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

/// Use the same rendered caret as the gutter so wrapped lines stay aligned.
class CurrentLineHighlight extends CustomPainter {
  CurrentLineHighlight(
    this.editable,
    this.selection,
    ScrollController scroll,
    this.color,
  ) : super(repaint: scroll);
  final RenderEditable? Function() editable;
  final TextSelection selection;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final render = editable();
    if (render == null ||
        !render.hasSize ||
        !selection.isValid ||
        !selection.isCollapsed) {
      return;
    }
    final rect = render.getLocalRectForCaret(selection.extent);
    final line = Rect.fromLTWH(
      0,
      rect.center.dy - render.preferredLineHeight / 2,
      size.width,
      render.preferredLineHeight,
    );
    if (line.overlaps(Offset.zero & size)) {
      canvas.drawRect(
        line.intersect(Offset.zero & size),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(CurrentLineHighlight old) =>
      old.selection != selection ||
      old.color != color ||
      old.editable != editable;
}
