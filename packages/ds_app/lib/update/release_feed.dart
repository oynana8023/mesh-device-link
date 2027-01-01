import 'dart:convert';

import 'app_version.dart';

/// 发布包里的一个文件。
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    this.sha256Hex,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;

  /// GitHub 会给每个 asset 一个 `sha256:...` 摘要；老仓库/老 API 可能没有，
  /// 所以允许为空 —— 空就退化成「只比大小」，并在下载结果里如实标注。
  final String? sha256Hex;

  bool get hasChecksum => sha256Hex != null && sha256Hex!.isNotEmpty;

  static ReleaseAsset? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final url = raw['browser_download_url'];
    if (name is! String || name.isEmpty) return null;
    if (url is! String || url.isEmpty) return null;
    final size = raw['size'];
    var digest = raw['digest'];
    String? sha;
    if (digest is String && digest.startsWith('sha256:')) {
      sha = digest.substring('sha256:'.length).toLowerCase();
    }
    return ReleaseAsset(
      name: name,
      downloadUrl: url,
      sizeBytes: size is int ? size : 0,
      sha256Hex: sha,
    );
  }
}

/// 一次发布。
class ReleaseInfo {
  const ReleaseInfo({
    required this.tag,
    required this.title,
    required this.notes,
    required this.prerelease,
    required this.draft,
    required this.publishedAt,
    required this.assets,
    this.version,
  });

  final String tag;
  final String title;
  final String notes;
  final bool prerelease;
  final bool draft;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;
  final AppVersion? version;

  static ReleaseInfo? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final tag = raw['tag_name'];
    if (tag is! String || tag.trim().isEmpty) return null;
    final assetsRaw = raw['assets'];
    final assets = <ReleaseAsset>[];
    if (assetsRaw is List) {
      for (final item in assetsRaw) {
        final asset = ReleaseAsset.tryParse(item);
        if (asset != null) assets.add(asset);
      }
    }
    final notes = raw['body'];
    final title = raw['name'];
    final published = raw['published_at'];
    return ReleaseInfo(
      tag: tag.trim(),
      title: title is String && title.trim().isNotEmpty
          ? title.trim()
          : tag.trim(),
      notes: notes is String ? notes : '',
      prerelease: raw['prerelease'] == true,
      draft: raw['draft'] == true,
      publishedAt: published is String ? DateTime.tryParse(published) : null,
      assets: assets,
      version: AppVersion.tryParse(tag),
    );
  }

  /// GitHub Releases API 返回的是一个数组；解析失败一律当「没有发布」处理，
  /// 不让一段坏 JSON 把设置页卡在那里转圈。
  static List<ReleaseInfo> parseList(String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return const <ReleaseInfo>[];
    }
    if (decoded is! List) return const <ReleaseInfo>[];
    final result = <ReleaseInfo>[];
    for (final item in decoded) {
      final release = tryParse(item);
      if (release != null) result.add(release);
    }
    return result;
  }
}

/// 挑出「本平台该下哪个包」。
///
/// Windows 我们发 `device-mesh-windows-<ver>-setup.exe`（安装器，装完有开始
/// 菜单与卸载入口）；安卓按 ABI 分包，优先 arm64 —— 现在几乎全是 arm64，
/// 真碰到 armeabi-v7a 的老机器也只能给 arm64 包并在 UI 里说清楚。
ReleaseAsset? pickUpdateAsset(ReleaseInfo release, String platform) {
  final assets =
      release.assets.where((a) => a.sizeBytes != 0 || a.downloadUrl.isNotEmpty);
  bool endsWith(String name, String suffix) =>
      name.toLowerCase().endsWith(suffix.toLowerCase());

  if (platform == 'windows') {
    for (final asset in assets) {
      if (endsWith(asset.name, '-setup.exe')) return asset;
    }
    for (final asset in assets) {
      if (endsWith(asset.name, '.exe')) return asset;
    }
    return null;
  }
  if (platform == 'android') {
    for (final asset in assets) {
      final lower = asset.name.toLowerCase();
      if (lower.endsWith('.apk') && lower.contains('arm64-v8a')) return asset;
    }
    for (final asset in assets) {
      if (endsWith(asset.name, '.apk')) return asset;
    }
    return null;
  }
  return null;
}

/// 待更新的目标版本。
class UpdateCandidate {
  const UpdateCandidate({
    required this.version,
    required this.tag,
    required this.asset,
    required this.notes,
  });

  final AppVersion version;
  final String tag;
  final ReleaseAsset asset;
  final String notes;

  bool get hasChecksum => asset.hasChecksum;
}

/// 从发布列表里选出要提示的那一条。
///
/// 规则：跳过草稿与预发布；版本必须严格高于当前版本；必须有本平台能用的包。
/// 同名版本取第一条 —— 发布列表按时间倒序，第一条就是最新的。
UpdateCandidate? selectUpdate({
  required List<ReleaseInfo> releases,
  required AppVersion current,
  required String platform,
}) {
  UpdateCandidate? best;
  for (final release in releases) {
    if (release.draft || release.prerelease) continue;
    final version = release.version;
    if (version == null) continue;
    if (!version.isNewerThan(current)) continue;
    final asset = pickUpdateAsset(release, platform);
    if (asset == null) continue;
    if (best != null && !version.isNewerThan(best.version)) continue;
    best = UpdateCandidate(
      version: version,
      tag: release.tag,
      asset: asset,
      notes: release.notes,
    );
  }
  return best;
}
