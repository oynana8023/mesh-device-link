import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_app/update/app_version.dart';
import 'package:ds_app/update/release_feed.dart';
import 'package:ds_app/update/sha256.dart';
import 'package:ds_app/update/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// 造一条 GitHub 风格的发布 JSON。
Map<String, Object?> _release({
  required String tag,
  bool draft = false,
  bool prerelease = false,
  List<Map<String, Object?>> assets = const [],
  String body = '',
}) =>
    <String, Object?>{
      'tag_name': tag,
      'name': 'DeviceMesh $tag',
      'draft': draft,
      'prerelease': prerelease,
      'published_at': '2027-01-01T00:00:00Z',
      'body': body,
      'assets': assets,
    };

Map<String, Object?> _asset(String name, {String? sha, int size = 4}) =>
    <String, Object?>{
      'name': name,
      'size': size,
      'browser_download_url': 'https://example.test/$name',
      if (sha != null) 'digest': 'sha256:$sha',
    };

UpdateService _service({
  required String releasesBody,
  String platform = 'windows',
  String current = '0.4.1',
  Uint8List? payload,
  Object? jsonError,
  Object? bytesError,
  String? scriptedChecksum,
  String? stagingOverride,
  InstallerLauncher? launcher,
}) {
  final bytes = payload ?? Uint8List.fromList(utf8.encode('mesh'));
  return UpdateService(
    releasesUri: Uri.parse('https://api.example.test/releases'),
    currentVersion: AppVersion.tryParse(current)!,
    platform: platform,
    fetchJson: (_) async {
      if (jsonError != null) throw jsonError;
      return releasesBody;
    },
    fetchBytes: (url, {onProgress}) async {
      if (bytesError != null) throw bytesError;
      onProgress?.call(bytes.length ~/ 2, bytes.length);
      onProgress?.call(bytes.length, bytes.length);
      return bytes;
    },
    launchInstaller: launcher ?? (_) async => true,
    stagingDirectory: () async =>
        stagingOverride ?? Directory.systemTemp.createTempSync('mesh-upd').path,
  );
}

void main() {
  group('SHA-256', () {
    test('公开测试向量', () {
      expect(sha256OfText(''),
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(sha256OfText('abc'),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    });

    test('逐字节喂与一次性喂结果一致', () {
      final data = Uint8List(257)..fillRange(0, 257, 0x41);
      final hasher = Sha256();
      for (final byte in data) {
        hasher.add(<int>[byte]);
      }
      expect(hasher.digestHex(), sha256Hex(data));
    });

    test('取过摘要后不允许再喂', () {
      final hasher = Sha256()..add(<int>[1, 2, 3]);
      hasher.digest();
      expect(() => hasher.add(<int>[4]), throwsStateError);
    });
  });

  group('版本号', () {
    test('认 v 前缀、两位、构建号', () {
      expect(AppVersion.tryParse('v0.4.1'), const AppVersion(0, 4, 1));
      expect(AppVersion.tryParse('1.2'), const AppVersion(1, 2, 0));
      expect(AppVersion.tryParse('1.2.3+45')?.build, 45);
    });

    test('垃圾输入一律 null，不猜', () {
      expect(AppVersion.tryParse(''), isNull);
      expect(AppVersion.tryParse(null), isNull);
      expect(AppVersion.tryParse('nightly'), isNull);
      expect(AppVersion.tryParse('1.2.3.4'), isNull);
      expect(AppVersion.tryParse('1..3'), isNull);
    });

    test('1.10 比 1.9 新，构建号不参与比较', () {
      expect(
          AppVersion.tryParse('1.10.0')!
              .isNewerThan(AppVersion.tryParse('1.9.9')!),
          isTrue);
      expect(
          AppVersion.tryParse('1.2.3+9')!
              .isNewerThan(AppVersion.tryParse('1.2.3+1')!),
          isFalse);
    });
  });

  group('发布列表解析', () {
    test('坏 JSON 当没有发布，不抛异常', () {
      expect(ReleaseInfo.parseList('<html>502</html>'), isEmpty);
      expect(ReleaseInfo.parseList('{"message":"rate limit"}'), isEmpty);
    });

    test('缺 download_url 的 asset 直接丢掉', () {
      final list = ReleaseInfo.parseList(jsonEncode(<Object?>[
        _release(tag: 'v1.0.0', assets: <Map<String, Object?>>[
          <String, Object?>{'name': '空的.exe', 'size': 1},
          _asset('device-mesh-windows-1.0.0-setup.exe'),
        ]),
      ]));
      expect(list.single.assets.map((a) => a.name),
          <String>['device-mesh-windows-1.0.0-setup.exe']);
    });

    test('digest 取出 sha256 十六进制', () {
      final list = ReleaseInfo.parseList(jsonEncode(<Object?>[
        _release(
            tag: 'v1.0.0',
            assets: <Map<String, Object?>>[_asset('a.exe', sha: 'ABCDEF')]),
      ]));
      expect(list.single.assets.single.sha256Hex, 'abcdef');
      expect(list.single.assets.single.hasChecksum, isTrue);
    });

    test('一律跳过 draft 与 prerelease', () {
      final releases = ReleaseInfo.parseList(jsonEncode(<Object?>[
        _release(
            tag: 'v9.9.9',
            prerelease: true,
            assets: <Map<String, Object?>>[_asset('x-setup.exe')]),
        _release(
            tag: 'v8.8.8',
            draft: true,
            assets: <Map<String, Object?>>[_asset('y-setup.exe')]),
        _release(tag: 'v0.5.0', assets: <Map<String, Object?>>[
          _asset('device-mesh-windows-0.5.0-setup.exe')
        ]),
      ]));
      final picked = selectUpdate(
        releases: releases,
        current: const AppVersion(0, 4, 1),
        platform: 'windows',
      );
      expect(picked?.version, const AppVersion(0, 5, 0));
    });

    test('不比当前版本新就不提示', () {
      final releases = ReleaseInfo.parseList(jsonEncode(<Object?>[
        _release(
            tag: 'v0.4.1',
            assets: <Map<String, Object?>>[_asset('a-setup.exe')]),
      ]));
      expect(
          selectUpdate(
              releases: releases,
              current: const AppVersion(0, 4, 1),
              platform: 'windows'),
          isNull);
    });

    test('多个新版本取最高的那个', () {
      final releases = ReleaseInfo.parseList(jsonEncode(<Object?>[
        _release(
            tag: 'v0.6.0',
            assets: <Map<String, Object?>>[_asset('a-setup.exe')]),
        _release(
            tag: 'v0.10.0',
            assets: <Map<String, Object?>>[_asset('b-setup.exe')]),
        _release(
            tag: 'v0.7.0',
            assets: <Map<String, Object?>>[_asset('c-setup.exe')]),
      ]));
      final picked = selectUpdate(
        releases: releases,
        current: const AppVersion(0, 4, 1),
        platform: 'windows',
      );
      expect(picked?.version, const AppVersion(0, 10, 0));
      expect(picked?.asset.name, 'b-setup.exe');
    });
  });

  group('选包', () {
    final release = ReleaseInfo.tryParse(_release(
      tag: 'v1.0.0',
      assets: <Map<String, Object?>>[
        _asset('device-mesh-windows-1.0.0.zip'),
        _asset('device-mesh-windows-1.0.0-setup.exe'),
        _asset('device-mesh-android-armeabi-v7a-release.apk'),
        _asset('device-mesh-android-arm64-v8a-release.apk'),
      ],
    ))!;

    test('Windows 优先安装器而不是绿色包', () {
      expect(pickUpdateAsset(release, 'windows')?.name,
          'device-mesh-windows-1.0.0-setup.exe');
    });

    test('安卓优先 arm64 包', () {
      expect(pickUpdateAsset(release, 'android')?.name,
          'device-mesh-android-arm64-v8a-release.apk');
    });

    test('未知平台不给包', () {
      expect(pickUpdateAsset(release, 'linux'), isNull);
    });
  });

  group('检查更新', () {
    test('网络失败如实报错，不假装最新', () async {
      final result = await _service(
        releasesBody: '[]',
        jsonError: const SocketException('offline'),
      ).check();
      expect(result.ok, isFalse);
      expect(result.hasUpdate, isFalse);
      expect(result.error, contains('SocketException'));
    });

    test('仓库一条发布都没有时明确说 no-releases', () async {
      final result = await _service(releasesBody: '[]').check();
      expect(result.ok, isFalse);
      expect(result.error, 'no-releases');
    });

    test('有新版本时给出候选与摘要', () async {
      final body = jsonEncode(<Object?>[
        _release(tag: 'v0.5.0', body: '修好了声音', assets: <Map<String, Object?>>[
          _asset('device-mesh-windows-0.5.0-setup.exe', sha: 'ab' * 32, size: 4)
        ]),
      ]);
      final result = await _service(releasesBody: body).check();
      expect(result.hasUpdate, isTrue);
      expect(result.candidate!.version, const AppVersion(0, 5, 0));
      expect(result.candidate!.hasChecksum, isTrue);
      expect(result.latest, const AppVersion(0, 5, 0));
    });

    test('已是最新时 upToDate', () async {
      final body = jsonEncode(<Object?>[
        _release(tag: 'v0.4.1', assets: <Map<String, Object?>>[
          _asset('device-mesh-windows-0.4.1-setup.exe')
        ]),
      ]);
      final result = await _service(releasesBody: body).check();
      expect(result.upToDate, isTrue);
      expect(result.latest, const AppVersion(0, 4, 1));
    });
  });

  group('下载与校验', () {
    UpdateCandidate candidate({String? sha, int size = 4}) => UpdateCandidate(
          version: const AppVersion(0, 5, 0),
          tag: 'v0.5.0',
          notes: '',
          asset: ReleaseAsset(
            name: 'device-mesh-windows-0.5.0-setup.exe',
            downloadUrl: 'https://example.test/setup.exe',
            sizeBytes: size,
            sha256Hex: sha,
          ),
        );

    test('摘要不对就判定失败，且不留下文件', () async {
      final dir = Directory.systemTemp.createTempSync('mesh-upd-bad');
      final service = _service(
        releasesBody: '[]',
        stagingOverride: dir.path,
        scriptedChecksum: null,
      );
      final result = await service.download(candidate(sha: 'ff' * 32));
      expect(result.ok, isFalse);
      expect(result.error, 'checksum-mismatch');
      expect(dir.listSync(), isEmpty);
      dir.deleteSync(recursive: true);
    });

    test('大小不符就判定失败', () async {
      final result =
          await _service(releasesBody: '[]').download(candidate(size: 999));
      expect(result.ok, isFalse);
      expect(result.error, 'size-mismatch');
    });

    test('摘要正确时落盘，进度回调能收到收到量', () async {
      final payload = Uint8List.fromList(utf8.encode('mesh'));
      final dir = Directory.systemTemp.createTempSync('mesh-upd-ok');
      final progresses = <int>[];
      final service = _service(
        releasesBody: '[]',
        payload: payload,
        stagingOverride: dir.path,
      );
      final result = await service.download(
        candidate(sha: sha256Hex(payload), size: payload.length),
        onProgress: (received, total) => progresses.add(received),
      );
      expect(result.ok, isTrue);
      expect(result.checksumVerified, isTrue);
      expect(result.sizeVerified, isTrue);
      expect(File(result.path).readAsBytesSync(), payload);
      expect(progresses, isNotEmpty);
      expect(progresses.last, payload.length);
      dir.deleteSync(recursive: true);
    });

    test('远端没给摘要时仍然能装，但如实标注未校验', () async {
      final dir = Directory.systemTemp.createTempSync('mesh-upd-nosha');
      final service = _service(releasesBody: '[]', stagingOverride: dir.path);
      final result = await service.download(candidate());
      expect(result.ok, isTrue);
      expect(result.checksumVerified, isFalse);
      dir.deleteSync(recursive: true);
    });

    test('下载字节为空判失败', () async {
      final result = await _service(
        releasesBody: '[]',
        payload: Uint8List(0),
      ).download(candidate(size: 0));
      expect(result.ok, isFalse);
      expect(result.error, 'empty');
    });

    test('文件名里的路径穿越被清洗，落点仍在暂存目录内', () async {
      final dir = Directory.systemTemp.createTempSync('mesh-upd-trav');
      final service = _service(releasesBody: '[]', stagingOverride: dir.path);
      final evil = UpdateCandidate(
        version: const AppVersion(0, 5, 0),
        tag: 'v0.5.0',
        notes: '',
        asset: const ReleaseAsset(
          name: '../../evil.exe',
          downloadUrl: 'https://example.test/x',
          sizeBytes: 4,
        ),
      );
      final result = await service.download(evil);
      expect(result.ok, isTrue);
      expect(result.path, endsWith('evil.exe'));
      expect(result.path, isNot(contains('..')));
      expect(dir.listSync().length, 1);
      dir.deleteSync(recursive: true);
    });

    test('超过体积上限直接拒绝，不浪费流量', () async {
      final service = UpdateService(
        releasesUri: Uri.parse('https://api.example.test/releases'),
        currentVersion: const AppVersion(0, 4, 1),
        platform: 'windows',
        maxBytes: 10,
        fetchJson: (_) async => '[]',
        fetchBytes: (url, {onProgress}) async => throw StateError('不该被调用'),
        launchInstaller: (_) async => true,
        stagingDirectory: () async => Directory.systemTemp.path,
      );
      final result = await service.download(candidate(size: 999));
      expect(result.ok, isFalse);
      expect(result.error, 'too-large');
    });
  });

  group('安装', () {
    test('空路径不去起进程', () async {
      var called = false;
      final service = _service(
        releasesBody: '[]',
        launcher: (_) async {
          called = true;
          return true;
        },
      );
      expect(await service.install(''), isFalse);
      expect(called, isFalse);
    });

    test('起安装器抛异常时返回 false，不把异常抛给 UI', () async {
      final service = _service(
        releasesBody: '[]',
        launcher: (_) async => throw const ProcessException('x', <String>[]),
      );
      expect(await service.install('/tmp/x.exe'), isFalse);
    });
  });
}
