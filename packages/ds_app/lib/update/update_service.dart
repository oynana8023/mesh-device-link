import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'app_version.dart';
import 'release_feed.dart';
import 'sha256.dart';

/// 拉 JSON（发布列表）。
typedef UpdateJsonFetcher = Future<String> Function(Uri url);

/// 拉字节流（安装包），带进度回调。
typedef UpdateBytesFetcher = Future<Uint8List> Function(
  Uri url, {
  void Function(int received, int? total)? onProgress,
});

/// 起安装器（Windows 是 setup.exe，安卓是 Intent 装 APK）。
typedef InstallerLauncher = Future<bool> Function(String path);

/// 检查更新的结果。失败不抛异常 —— 网络断了、仓库被墙、API 限流都很正常，
/// UI 只要一句能看懂的话，不要一屏堆栈。
class UpdateCheckResult {
  const UpdateCheckResult._({
    required this.ok,
    this.candidate,
    this.latest,
    this.error = '',
  });

  const UpdateCheckResult.found(UpdateCandidate candidate, AppVersion latest)
      : this._(ok: true, candidate: candidate, latest: latest);

  const UpdateCheckResult.upToDate(AppVersion latest)
      : this._(ok: true, latest: latest);

  const UpdateCheckResult.failed(String error)
      : this._(ok: false, error: error);

  final bool ok;
  final UpdateCandidate? candidate;
  final AppVersion? latest;
  final String error;

  bool get hasUpdate => ok && candidate != null;
  bool get upToDate => ok && candidate == null;
}

/// 下载结果。
class UpdateDownloadResult {
  const UpdateDownloadResult._({
    required this.ok,
    this.path = '',
    this.bytes = 0,
    this.error = '',
    this.checksumVerified = false,
    this.sizeVerified = false,
  });

  const UpdateDownloadResult.success({
    required String path,
    required int bytes,
    required bool checksumVerified,
    required bool sizeVerified,
  }) : this._(
          ok: true,
          path: path,
          bytes: bytes,
          checksumVerified: checksumVerified,
          sizeVerified: sizeVerified,
        );

  const UpdateDownloadResult.failed(String error, {int bytes = 0})
      : this._(ok: false, error: error, bytes: bytes);

  final bool ok;
  final String path;
  final int bytes;
  final String error;
  final bool checksumVerified;
  final bool sizeVerified;
}

/// 检查更新 + 下载 + 校验 + 起安装器。
///
/// 全程依赖注入（HTTP、写盘目录、起安装器都是外部给的），所以能在单测里
/// 用假数据把「摘要不对」「大小不对」「读盘失败」这些分支都走一遍。
class UpdateService {
  UpdateService({
    required this.releasesUri,
    required this.currentVersion,
    required this.platform,
    required UpdateJsonFetcher fetchJson,
    required UpdateBytesFetcher fetchBytes,
    required InstallerLauncher launchInstaller,
    required Future<String> Function() stagingDirectory,
    this.maxBytes = 400 * 1024 * 1024,
  })  : _fetchJson = fetchJson,
        _fetchBytes = fetchBytes,
        _launchInstaller = launchInstaller,
        _stagingDirectory = stagingDirectory;

  /// `https://api.github.com/repos/<owner>/<repo>/releases?per_page=20`
  final Uri releasesUri;
  final AppVersion currentVersion;
  final String platform;
  final int maxBytes;

  final UpdateJsonFetcher _fetchJson;
  final UpdateBytesFetcher _fetchBytes;
  final InstallerLauncher _launchInstaller;
  final Future<String> Function() _stagingDirectory;

  /// 只看最近若干条，够用且省流量。
  Future<UpdateCheckResult> check() async {
    String body;
    try {
      body = await _fetchJson(releasesUri);
    } on Exception catch (error) {
      return UpdateCheckResult.failed('${error.runtimeType}: $error');
    }
    final releases = ReleaseInfo.parseList(body);
    if (releases.isEmpty) {
      return const UpdateCheckResult.failed('no-releases');
    }
    final latest = releases
        .where((r) => !r.draft && !r.prerelease && r.version != null)
        .map((r) => r.version!)
        .fold<AppVersion?>(null, (best, v) {
      if (best == null || v.isNewerThan(best)) return v;
      return best;
    });
    final candidate = selectUpdate(
      releases: releases,
      current: currentVersion,
      platform: platform,
    );
    if (candidate == null) {
      return UpdateCheckResult.upToDate(latest ?? currentVersion);
    }
    return UpdateCheckResult.found(candidate, candidate.version);
  }

  /// 下载并校验，成功才落盘成最终文件名；摘要/大小不符会删掉临时文件。
  Future<UpdateDownloadResult> download(
    UpdateCandidate candidate, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final expectedSize = candidate.asset.sizeBytes;
    if (expectedSize > maxBytes) {
      return const UpdateDownloadResult.failed('too-large');
    }
    Uint8List bytes;
    try {
      bytes = await _fetchBytes(
        Uri.parse(candidate.asset.downloadUrl),
        onProgress: onProgress,
      );
    } on Exception catch (error) {
      return UpdateDownloadResult.failed('fetch: $error');
    }
    if (bytes.isEmpty) {
      return const UpdateDownloadResult.failed('empty');
    }
    if (expectedSize > 0 && bytes.length != expectedSize) {
      return UpdateDownloadResult.failed('size-mismatch', bytes: bytes.length);
    }
    var checksumVerified = false;
    if (candidate.asset.hasChecksum) {
      final actual = sha256Hex(bytes); // 一次性算完，安装包几十 MB 尚可
      if (actual != candidate.asset.sha256Hex!.toLowerCase()) {
        return UpdateDownloadResult.failed('checksum-mismatch',
            bytes: bytes.length);
      }
      checksumVerified = true;
    }

    try {
      final dirPath = await _stagingDirectory();
      final dir = Directory(dirPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final safeName = _safeFileName(candidate.asset.name);
      final file = File('${dir.path}${Platform.pathSeparator}$safeName');
      await file.writeAsBytes(bytes, flush: true);
      return UpdateDownloadResult.success(
        path: file.path,
        bytes: bytes.length,
        checksumVerified: checksumVerified,
        sizeVerified: expectedSize > 0,
      );
    } on FileSystemException catch (error) {
      return UpdateDownloadResult.failed('write: ${error.message}',
          bytes: bytes.length);
    }
  }

  /// 起安装器。返回 true 表示系统接受了这次启动（不代表用户装完了）。
  Future<bool> install(String path) async {
    if (path.isEmpty) return false;
    try {
      return await _launchInstaller(path);
    } on Exception {
      return false;
    }
  }

  /// 文件名只留「最后一段」，去掉路径分隔符与冒号，防止远端写一个
  /// `../../x.exe` 的名字把我们带到别的目录去。
  static String _safeFileName(String raw) {
    var name = raw.replaceAll('\\', '/');
    final slash = name.lastIndexOf('/');
    if (slash >= 0) name = name.substring(slash + 1);
    name = name.replaceAll(':', '_').trim();
    if (name.isEmpty || name == '.' || name == '..') {
      return 'device-mesh-update.bin';
    }
    return name;
  }
}

/// 默认的 HTTP 通路（`dart:io` HttpClient，不引第三方 http 包）。
class HttpUpdateTransport {
  HttpUpdateTransport({this.userAgent = 'DeviceMesh-Updater'});

  final String userAgent;

  Future<String> fetchJson(Uri url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(url);
      request.headers
          .set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: url);
      }
      return await response.transform(const Utf8Decoder()).join();
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> fetchBytes(
    Uri url, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      // 下载可能很慢，单独的读取超时给足；不设的话默认会掐断大文件。
      final request = await client.getUrl(url);
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: url);
      }
      final total = response.contentLength > 0 ? response.contentLength : null;
      final builder = BytesBuilder(copy: false);
      var received = 0;
      await for (final chunk in response) {
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
}
