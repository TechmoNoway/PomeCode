import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

Future<ui.Rect?> findSimulatorScreen(ui.Image window, ui.Image screen) async {
  final windowPixels = await window.toByteData();
  final screenPixels = await screen.toByteData();
  if (windowPixels == null || screenPixels == null) return null;

  return _findScreen(
    windowPixels,
    window.width,
    window.height,
    screenPixels,
    screen.width,
    screen.height,
  );
}

Future<ui.Rect?> _findScreen(
  ByteData windowPixels,
  int windowWidth,
  int windowHeight,
  ByteData screenPixels,
  int screenWidth,
  int screenHeight,
) {
  return Isolate.run(() {
    const columns = 8;
    const rows = 11;
    final referenceOffsets = <(double, double, int)>[];
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final x = (column + 1) / (columns + 1);
        final y = (row + 1) / (rows + 1);
        final index =
            ((y * screenHeight).floor() * screenWidth +
                (x * screenWidth).floor()) *
            4;
        referenceOffsets.add((x, y, index));
      }
    }
    final firstColor = referenceOffsets.first.$3;
    final distinct = referenceOffsets.where((sample) {
      var difference = 0;
      for (var channel = 0; channel < 3; channel++) {
        difference +=
            (screenPixels.getUint8(sample.$3 + channel) -
                    screenPixels.getUint8(firstColor + channel))
                .abs();
      }
      return difference > 64;
    });
    if (distinct.length < 6) return null;

    final aspect = screenHeight / screenWidth;
    ui.Rect? best;
    var difference = double.infinity;
    void compare(int left, int top, int width) {
      final height = (width * aspect).round();
      if (left < 0 ||
          top < 0 ||
          left + width > windowWidth ||
          top + height > windowHeight) {
        return;
      }
      var score = 0;
      for (final (x, y, referenceOffset) in referenceOffsets) {
        final index =
            ((top + (y * height).floor()) * windowWidth +
                left +
                (x * width).floor()) *
            4;
        for (var channel = 0; channel < 3; channel++) {
          score +=
              (windowPixels.getUint8(index + channel) -
                      screenPixels.getUint8(referenceOffset + channel))
                  .abs();
        }
        if (score >= difference) return;
      }
      difference = score.toDouble();
      best = ui.Rect.fromLTWH(
        left.toDouble(),
        top.toDouble(),
        width.toDouble(),
        height.toDouble(),
      );
    }

    final maximumWidth = (windowHeight / aspect).floor().clamp(1, windowWidth);
    final step = (maximumWidth / 48).round().clamp(2, 24);
    // The mirrored phone normally occupies most of the captured window.
    for (var width = maximumWidth; width >= maximumWidth / 2; width -= step) {
      final height = (width * aspect).round();
      for (var top = 0; top + height <= windowHeight; top += step) {
        for (var left = 0; left + width <= windowWidth; left += step) {
          compare(left, top, width);
        }
      }
    }
    final coarse = best;
    if (coarse == null) return null;
    for (
      var width = coarse.width.toInt() - step;
      width <= coarse.width + step;
      width++
    ) {
      for (
        var top = coarse.top.toInt() - step;
        top <= coarse.top + step;
        top++
      ) {
        for (
          var left = coarse.left.toInt() - step;
          left <= coarse.left + step;
          left++
        ) {
          compare(left, top, width);
        }
      }
    }
    if (difference / (referenceOffsets.length * 3) > 22) return null;
    final result = best!;
    return ui.Rect.fromLTRB(
      result.left / windowWidth,
      result.top / windowHeight,
      result.right / windowWidth,
      result.bottom / windowHeight,
    );
  });
}
