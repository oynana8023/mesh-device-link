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

  group('asNonNegativeInt 非负整数守卫', () {
    test('合法非负整数返回原值', () {
      expect(asNonNegativeInt(42, 0), 42);
      expect(asNonNegativeInt(0, 7), 0);
    });

    test('负值 / 非有限 / null / 类型不符回落 fallback', () {
      expect(asNonNegativeInt(-3, 7), 7);
      expect(asNonNegativeInt(double.nan, 7), 7);
      expect(asNonNegativeInt(double.infinity, 7), 7);
      expect(asNonNegativeInt(null, 7), 7);
      expect(asNonNegativeInt('5', 7), 7);
    });
  });

  group('asNullableNonNegativeInt 可空非负整数', () {
    test('合法非负整数返回原值，其余返回 null', () {
      expect(asNullableNonNegativeInt(42), 42);
      expect(asNullableNonNegativeInt(-1), null);
      expect(asNullableNonNegativeInt(double.nan), null);
      expect(asNullableNonNegativeInt(null), null);
      expect(asNullableNonNegativeInt('x'), null);
    });
  });

  group('asNonNegativeDouble 非负浮点', () {
    test('合法非负返回原值，负值 / 非有限回落 fallback', () {
      expect(asNonNegativeDouble(3.5, 0), 3.5);
      expect(asNonNegativeDouble(-2, 0), 0);
      expect(asNonNegativeDouble(double.nan, 1.5), 1.5);
    });
  });

  group('asNullableFiniteDouble 可空有限浮点', () {
    test('有限数返回原值，非有限返回 null', () {
      expect(asNullableFiniteDouble(-2.5), -2.5);
      expect(asNullableFiniteDouble(double.nan), null);
      expect(asNullableFiniteDouble(double.infinity), null);
      expect(asNullableFiniteDouble(null), null);
    });
  });

  group('字符串类型守卫', () {
    test('asStringOrNull：字符串保留，其余回落 null', () {
      expect(asStringOrNull('abc'), 'abc');
      expect(asStringOrNull(''), '');
      expect(asStringOrNull(null), isNull);
      expect(asStringOrNull(1), isNull);
      expect(asStringOrNull(true), isNull);
      expect(asStringOrNull([]), isNull);
      expect(asStringOrNull({}), isNull);
    });

    test('asStringOrEmpty：字符串保留，其余回落空串', () {
      expect(asStringOrEmpty('x'), 'x');
      expect(asStringOrEmpty(null), '');
      expect(asStringOrEmpty(2), '');
      expect(asStringOrEmpty(false), '');
      expect(asStringOrEmpty([]), '');
    });
  });

  group('asPercent / asNullablePercent 百分比钳制', () {
    test('越界钳到 0–100，非法回落', () {
      expect(asPercent(150, 0), 100);
      expect(asPercent(-40, 0), 0);
      expect(asPercent(55, 0), 55);
      expect(asPercent(double.nan, 12), 12);
    });

    test('可空百分比非法返回 null', () {
      expect(asNullablePercent(200), 100);
      expect(asNullablePercent(-10), 0);
      expect(asNullablePercent(double.nan), null);
      expect(asNullablePercent(null), null);
    });
  });
}
