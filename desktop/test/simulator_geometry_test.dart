import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pomecode_desktop/simulator_geometry.dart';

Future<ui.Image> render(
  int width,
  int height,
  void Function(ui.Canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'finds the phone pixels inside a window with a toolbar and bezel',
    () async {
      void drawScreen(ui.Canvas canvas) {
        canvas.drawColor(const ui.Color(0xffeeeeee), ui.BlendMode.src);
        canvas.drawRect(
          const ui.Rect.fromLTWH(9, 16, 19, 34),
          ui.Paint()..color = const ui.Color(0xff285587),
        );
        canvas.drawRect(
          const ui.Rect.fromLTWH(26, 52, 19, 29),
          ui.Paint()..color = const ui.Color(0xffc07132),
        );
      }

      final phone = await render(50, 100, drawScreen);
      final window = await render(80, 145, (canvas) {
        canvas.drawColor(const ui.Color(0xff111111), ui.BlendMode.src);
        canvas.drawImage(phone, const ui.Offset(13, 23), ui.Paint());
      });
      try {
        final rect = await findSimulatorScreen(window, phone);
        expect(rect, isNotNull);
        expect(rect!.left, closeTo(13 / 80, .035));
        expect(rect.top, closeTo(23 / 145, .035));
        expect(rect.width, closeTo(50 / 80, .035));
      } finally {
        phone.dispose();
        window.dispose();
      }
    },
  );

  test('declines alignment for a blank phone screen', () async {
    final image = await render(50, 100, (canvas) {
      canvas.drawColor(const ui.Color(0xff111111), ui.BlendMode.src);
    });
    try {
      expect(await findSimulatorScreen(image, image), isNull);
    } finally {
      image.dispose();
    }
  });
}
