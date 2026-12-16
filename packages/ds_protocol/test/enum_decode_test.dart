import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  group('asNumOr 有限值守卫', () {
    test('合法有限数返回原值', () {
      expect(asNumOr(42, 0), 42);
      expect(asNumOr(-3.5, 0), -3.5);
    });

    test('null / 类型不符回落 fallback', () {
      expect(asNumOr(null, 7), 7);
      expect(asNumOr('12', 7), 7);
      expect(asNumOr(true, 7), 7);
      expect(asNumOr([], 7), 7);
    });

    test('NaN / Infinity 非有限数回落 fallback', () {
      expect(asNumOr(double.nan, 9), 9);
      expect(asNumOr(double.infinity, 9), 9);
      expect(asNumOr(double.negativeInfinity, 9), 9);
    });
  });

  group('decodeEnum 安全回落', () {
    test('未知 / 空名称回落 fallback', () {
      final fallback = Permission.values.first;
      expect(decodeEnum(Permission.values, 'nope', fallback), fallback);
      expect(decodeEnum(Permission.values, '', fallback), fallback);
      expect(decodeEnum(Permission.values, null, fallback), fallback);
    });
  });
}
