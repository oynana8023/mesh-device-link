/// 版本号解析与比较。
///
/// 只认 `主.次.修订[+构建]` 这一种（前面可带 `v`），因为发布流水线就是按
/// tag 生成这个形状；解析不出来就返回 null —— 宁可「不提示更新」，也不要
/// 因为一个怪的 tag 把用户带进死循环（反复提示同一个版本）。
class AppVersion implements Comparable<AppVersion> {
  const AppVersion(this.major, this.minor, this.patch, {this.build});

  final int major;
  final int minor;
  final int patch;

  /// `1.2.3+45` 里的 45；只有它不算「版本更高」，比较时忽略。
  final int? build;

  static AppVersion? tryParse(String? raw) {
    if (raw == null) return null;
    var text = raw.trim();
    if (text.isEmpty) return null;
    if (text.startsWith('v') || text.startsWith('V')) text = text.substring(1);
    // 先切掉构建号（`+45`），再要求剩下的全是数字与点。
    int? build;
    final plus = text.indexOf('+');
    if (plus >= 0) {
      final tail = text.substring(plus + 1).trim();
      build = int.tryParse(tail);
      text = text.substring(0, plus);
    }
    final parts = text.split('.');
    if (parts.length < 2 || parts.length > 3) return null;
    final numbers = <int>[];
    for (final part in parts) {
      if (part.isEmpty) return null;
      final value = int.tryParse(part);
      if (value == null || value < 0) return null;
      numbers.add(value);
    }
    while (numbers.length < 3) {
      numbers.add(0);
    }
    return AppVersion(numbers[0], numbers[1], numbers[2], build: build);
  }

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool isNewerThan(AppVersion other) => compareTo(other) > 0;

  @override
  String toString() =>
      build == null ? '$major.$minor.$patch' : '$major.$minor.$patch+$build';

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch;

  @override
  int get hashCode => Object.hash(major, minor, patch);
}
