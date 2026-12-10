import 'dart:math';

/// 6 位数字配对码的生成与校验。
///
/// 配对码用于两台设备之间的手动确认：一端展示本机配对码，另一端输入
/// 对端码发起邀请。校验仅做格式约束（6 位数字），不承担加密身份认证。
class PairingCode {
  static const int length = 6;

  static final _rng = Random.secure();

  /// 生成补零到 6 位的数字配对码，例如 `048213`。
  static String generate() =>
      _rng.nextInt(1000000).toString().padLeft(length, '0');

  /// 校验是否为 6 位数字。
  static bool isValid(String code) => RegExp(r'^\d{6}$').hasMatch(code.trim());
}
