import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

Uint8List _announce(Map<String, dynamic> body) =>
    Uint8List.fromList(utf8.encode(jsonEncode(body)));

void main() {
  test('解析合法宣告包：携带身份与直连地址，通道为局域网', () {
    final peer = LanDiscovery.parseAnnounce(
      _announce({
        'type': 'announce',
        'deviceId': 'dev-b',
        'info': {
          'displayName': 'Android 手机',
          'type': 'android',
          'systemVersion': 'Android 14',
        },
        'ts': 1700000000000,
      }),
      '192.168.1.20:37911',
      'dev-a',
    );

    expect(peer, isNotNull);
    expect(peer!.deviceId, 'dev-b');
    expect(peer.info.displayName, 'Android 手机');
    expect(peer.info.type, DeviceType.android);
    expect(peer.channel, ChannelMode.lan);
    // 未带 tcpPort 时回落到默认直连端口 37022，不再沿用 UDP 来源端口。
    expect(peer.address, '192.168.1.20:37022');
    expect(peer.online, isTrue);
    // 新发现对端默认仅查看遥测，不臆造扩展权限。
    expect(peer.permissions.values, {Permission.viewTelemetry});
  });

  test('宣告包携带 tcpPort 时直连地址使用该端口', () {
    final peer = LanDiscovery.parseAnnounce(
      _announce({
        'type': 'announce',
        'deviceId': 'dev-b',
        'info': {'displayName': 'Android 手机'},
        'tcpPort': 39000,
        'ts': 1700000000000,
      }),
      '192.168.1.20:37911',
      'dev-a',
    );
    expect(peer, isNotNull);
    expect(peer!.address, '192.168.1.20:39000');
  });

  test('越界 / 非法 tcpPort 回落到默认直连端口', () {
    for (final badPort in [0, 65536, -1, 99999, 'abc']) {
      final peer = LanDiscovery.parseAnnounce(
        _announce({
          'type': 'announce',
          'deviceId': 'dev-b',
          'info': {'displayName': 'Android 手机'},
          'tcpPort': badPort,
          'ts': 1700000000000,
        }),
        '192.168.1.20:37911',
        'dev-a',
      );
      expect(peer, isNotNull);
      expect(peer!.address, '192.168.1.20:37022', reason: '脏端口 $badPort');
    }
  });

  test('负时间戳回落到当前时间，不进入负 lastHeartbeatAt', () {
    final peer = LanDiscovery.parseAnnounce(
      _announce({
        'type': 'announce',
        'deviceId': 'dev-b',
        'info': {'displayName': 'Android 手机'},
        'ts': -1000,
      }),
      '192.168.1.20:37911',
      'dev-a',
    );
    expect(peer, isNotNull);
    expect(peer!.lastHeartbeatAt, greaterThanOrEqualTo(0));
  });

  test('本机包 / 非法 JSON / 缺字段 / 非宣告类型均被忽略', () {
    // 本机自身宣告不计入对端。
    expect(
      LanDiscovery.parseAnnounce(
        _announce({'type': 'announce', 'deviceId': 'self'}),
        '127.0.0.1:1',
        'self',
      ),
      isNull,
    );
    // 非法 JSON。
    expect(
      LanDiscovery.parseAnnounce(Uint8List.fromList([1, 2, 3]), 'x:1', 's'),
      isNull,
    );
    // 缺 deviceId。
    expect(
      LanDiscovery.parseAnnounce(
        _announce({'type': 'announce'}),
        'x:1',
        's',
      ),
      isNull,
    );
    // 非宣告类型。
    expect(
      LanDiscovery.parseAnnounce(
        _announce({'type': 'heartbeat', 'deviceId': 'b'}),
        'x:1',
        's',
      ),
      isNull,
    );
  });

  test('解析失败附带具体拒绝原因，便于真机诊断', () {
    expect(
      LanDiscovery.parseAnnounceWithReason(
        Uint8List.fromList([1, 2, 3]),
        'x:1',
        's',
      ).reason,
      'JSON 解码失败',
    );
    expect(
      LanDiscovery.parseAnnounceWithReason(
        _announce({'type': 'announce'}),
        'x:1',
        's',
      ).reason,
      '缺少 deviceId',
    );
    expect(
      LanDiscovery.parseAnnounceWithReason(
        _announce({'type': 'heartbeat', 'deviceId': 'b'}),
        'x:1',
        's',
      ).reason,
      contains('type 非 announce'),
    );
    expect(
      LanDiscovery.parseAnnounceWithReason(
        _announce({'type': 'announce', 'deviceId': 'self'}),
        '127.0.0.1:1',
        'self',
      ).reason,
      '本机自环包',
    );
  });

  test('info 缺字段时兜底为未知设备，不抛异常', () {
    final peer = LanDiscovery.parseAnnounce(
      _announce({'type': 'announce', 'deviceId': 'b'}),
      'x:1',
      's',
    );
    expect(peer, isNotNull);
    expect(peer!.info.type, DeviceType.unknown);
    expect(peer.info.displayName, isEmpty);
  });

  test('心跳在 TTL 内视为新鲜，超出 TTL 判为过期', () {
    const ttl = Duration(milliseconds: 300);
    const now = 1000;
    expect(LanDiscovery.isFresh(700, ttl, now), isTrue);
    expect(LanDiscovery.isFresh(699, ttl, now), isFalse);
    expect(LanDiscovery.isFresh(600, ttl, now), isFalse);
  });

  test('负时间戳与未来心跳均判为不可信过期', () {
    const ttl = Duration(milliseconds: 300);
    const now = 1000;
    expect(LanDiscovery.isFresh(-1, ttl, now), isFalse);
    expect(LanDiscovery.isFresh(0, ttl, now), isFalse);
    expect(LanDiscovery.isFresh(1500, ttl, now), isFalse);
    expect(LanDiscovery.isFresh(now, ttl, now), isTrue);
  });

  test('子网广播地址按 C 类网段推导，非法地址返回 null', () {
    expect(
      LanDiscovery.subnetBroadcastFor(InternetAddress('192.168.1.20')),
      '192.168.1.255',
    );
    expect(
      LanDiscovery.subnetBroadcastFor(InternetAddress('10.0.34.8')),
      '10.0.34.255',
    );
  });

  test('多接口逐接口推导子网广播，去重保序', () {
    final broadcasts = LanDiscovery.subnetBroadcastsFor([
      InternetAddress('192.168.43.1'), // 热点 softap 网段
      InternetAddress('10.0.34.8'), // 蜂窝 / 内网网段
      InternetAddress('192.168.43.20'), // 与首个同网段，应去重
    ]);
    expect(broadcasts, ['192.168.43.255', '10.0.34.255']);
    expect(LanDiscovery.subnetBroadcastsFor(const []), isEmpty);
  });

  test('EPERM 发送异常映射为可读诊断并保留原始信息，其余异常原样保留', () {
    final eperm = SocketException(
      'Send failed (OS Error: Operation not permitted, errno = 1), '
      'address = 0.0.0.0, port = 37021',
    );
    final desc = LanDiscovery.describeSendError(eperm);
    expect(desc, contains('本地网络发包被系统拒绝（EPERM）'));
    expect(desc, contains('Operation not permitted'));
    expect(desc, contains('errno = 1'));

    final other = SocketException('网络不可达');
    expect(LanDiscovery.describeSendError(other), contains('网络不可达'));
  });

  test('宣告开关：默认允许对外宣告，可动态切换关闭 / 开启', () {
    final enabled =
        LanDiscovery(deviceId: 's', info: const {'displayName': '本机'});
    expect(enabled.announceEnabled, true);

    final disabled = LanDiscovery(
        deviceId: 's',
        info: const {'displayName': '本机'},
        announceEnabled: false);
    expect(disabled.announceEnabled, false);

    disabled.announceEnabled = true;
    expect(disabled.announceEnabled, true);
    disabled.announceEnabled = false;
    expect(disabled.announceEnabled, false);
  });

  test('发现启动异常携带消息并经 toString 透出', () {
    final err = LanDiscoveryException('端口 37021 被占用');
    expect(err.message, '端口 37021 被占用');
    expect(err.toString(), '端口 37021 被占用');
  });
}
