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
