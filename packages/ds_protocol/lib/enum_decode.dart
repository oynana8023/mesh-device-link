/// 枚举解码工具。
///
/// 对端版本不一致、字段缺失或携带未知枚举名时，解码函数回落到默认值或
/// 过滤掉未知项，而不是像 `Enum.values.byName` 那样抛出 `ArgumentError`。
library;

/// 按名称安全解码枚举；名称为 null 或不在枚举内时返回 [fallback]。
T decodeEnum<T extends Enum>(List<T> values, String? name, T fallback) {
  if (name == null || name.isEmpty) return fallback;
  return values.asNameMap()[name] ?? fallback;
}

/// 按名称安全解码枚举；名称为 null 或不在枚举内时返回 null（用于列表过滤）。
T? decodeEnumOrNull<T extends Enum>(List<T> values, Object? name) {
  if (name is! String || name.isEmpty) return null;
  return values.asNameMap()[name];
}

/// 安全读取字符串字段：值为 null 或类型不符时返回 null，不抛异常。
String? asStringOrNull(Object? value) => value is String ? value : null;

/// 安全读取字符串字段：值为 null 或类型不符时回落空串。
String asStringOrEmpty(Object? value) => value is String ? value : '';

/// 安全读取数值字段：值为 null / 类型不符 / 非有限数（NaN、Infinity）时回落 [fallback]。
num asNumOr(Object? value, num fallback) =>
    value is num && value.isFinite ? value : fallback;

/// 安全读取布尔字段：值为 null 或类型不符时回落 [fallback]。
bool asBoolOr(Object? value, bool fallback) => value is bool ? value : fallback;

/// 安全读取可空布尔字段：值为 null 或类型不符时返回 null。
bool? asNullableBool(Object? value) => value is bool ? value : null;

/// 安全读取非负整数：值为 null / 类型不符 / 非有限数（NaN、Infinity）/
/// 负值时回落 [fallback]。用于时间戳、字节量、计数等不得为负的字段。
int asNonNegativeInt(Object? value, int fallback) {
  if (value is num && value.isFinite && value >= 0) return value.toInt();
  return fallback;
}

/// 安全读取可空非负整数：非法 / 非有限 / 负值时返回 null。
int? asNullableNonNegativeInt(Object? value) {
  if (value is num && value.isFinite && value >= 0) return value.toInt();
  return null;
}

/// 安全读取非负浮点：非法 / 非有限 / 负值时回落 [fallback]。
double asNonNegativeDouble(Object? value, double fallback) {
  if (value is num && value.isFinite && value >= 0) return value.toDouble();
  return fallback;
}

/// 安全读取可空有限浮点：非法 / 非有限数时返回 null（不做非负约束，
/// 适用于可负的平均负载等读数）。
double? asNullableFiniteDouble(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  return null;
}

/// 钳制到 [0, 100] 的百分比读数；非法 / 非有限数回落 [fallback]。
double asPercent(Object? value, double fallback) {
  if (value is! num || !value.isFinite) return fallback;
  return value.toDouble().clamp(0, 100).toDouble();
}

/// 钳制到 [0, 100] 的可空百分比；非法 / 非有限数返回 null。
double? asNullablePercent(Object? value) {
  if (value is! num || !value.isFinite) return null;
  return value.toDouble().clamp(0, 100).toDouble();
}
