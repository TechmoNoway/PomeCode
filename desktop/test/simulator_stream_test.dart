import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomecode_desktop/simulator_viewer.dart';

Stream<Uint8List> chunks(List<List<int>> values) =>
    Stream.fromIterable(values.map(Uint8List.fromList));

void main() {
  test('reads split frames and skips heartbeats', () async {
    final frames = await simulatorFrames(
      chunks([
        [0, 0],
        [0, 3, 1],
        [],
        [2, 3, 0, 0, 0, 0, 0, 0, 0, 1, 4],
      ]),
    ).toList();
    expect(frames, [
      [1, 2, 3],
      [4],
    ]);
  });

  test('rejects an oversized or incomplete frame', () async {
    for (final bytes in [
      [0, 64, 0, 1],
      [0, 0, 0],
      [0, 0, 0, 2, 1],
    ]) {
      await expectLater(
        simulatorFrames(chunks([bytes])),
        emitsError(isA<FormatException>()),
      );
    }
  });
}
