import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

void main() {
  group('SecureCipher 抽象', () {
    test('PlainCipher 透传字节且不标记加密', () {
      const cipher = PlainCipher();
      expect(cipher.isEncrypted, false);
      final data = Uint8List.fromList([1, 2, 3, 255]);
      final restored = cipher.open(cipher.seal(data));
      expect(restored, data);
    });

    test('透传往返不丢字节', () {
      const cipher = PlainCipher();
      final data = Uint8List.fromList(List<int>.generate(64, (i) => i % 256));
      expect(cipher.open(cipher.seal(data)), data);
    });
  });
}
