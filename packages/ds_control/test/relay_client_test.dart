import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  test('online 字段透传，缺失时按心跳 TTL 判定在线', () {
    final onlinePeer = peerDeviceFromRelay(<String, dynamic>{
      'deviceId': 'pc-1',
      'info': <String, dynamic>{
        'displayName': '家用电脑',
        'type': 'windows',
        'systemVersion': 'Windows 11',
      },
      'online': true,
      'lastSeen': 1700000000000,
    });

    expect(onlinePeer.deviceId, 'pc-1');
    expect(onlinePeer.info.displayName, '家用电脑');
    expect(onlinePeer.info.type, DeviceType.windows);
    expect(onlinePeer.online, isTrue);
    expect(onlinePeer.channel, ChannelMode.relay);
    // 新配对默认仅查看遥测，不臆造扩展权限。
    expect(onlinePeer.permissions.values, {Permission.viewTelemetry});
    expect(onlinePeer.lastHeartbeatAt, 1700000000000);

    // 无 online 字段且 lastSeen 为旧时间（超出 TTL）→ 判定离线，不硬编码在线。
    final stale = peerDeviceFromRelay(<String, dynamic>{
      'deviceId': 'pc-2',
      'lastSeen': 1000,
    });
    expect(stale.online, isFalse);
  });

  test('info 缺失或字段缺失时兜底为未知设备，不抛异常', () {
    final peer = peerDeviceFromRelay(<String, dynamic>{'deviceId': 'x-1'});

    expect(peer.deviceId, 'x-1');
    expect(peer.info.type, DeviceType.unknown);
    expect(peer.info.displayName, isEmpty);
    // 无心跳时间且未给 online 字段时按离线处理。
    expect(peer.online, isFalse);
  });

  test('负时间戳与未来心跳均判为不可信离线', () {
    expect(
      peerDeviceFromRelay(<String, dynamic>{
        'deviceId': 'x-2',
        'lastSeen': -5,
      }).online,
      isFalse,
    );
    expect(
      peerDeviceFromRelay(<String, dynamic>{
        'deviceId': 'x-3',
        'lastSeen': 99999999999999,
      }).online,
      isFalse,
    );
  });

  test('响应体非法 JSON 归一化为 RelayException，非对象回落空 map', () {
    expect(
      () => RelayClient.decodeRelayBody('{not-json'),
      throwsA(isA<RelayException>()),
    );
    // 数组 / 标量等非对象载荷回落空对象，不抛类型转换异常。
    expect(RelayClient.decodeRelayBody('[1,2,3]'), isEmpty);
    expect(RelayClient.decodeRelayBody('"str"'), isEmpty);
  });

  test('online 布尔值优先于心跳时间戳：false 即离线', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    expect(relayPeerIsOnline({'online': false}, now - 1000), isFalse);
    expect(relayPeerIsOnline({'online': true}, now - 99999999), isTrue);
  });

  test('online 非布尔回落 lastSeen：窗口内新鲜在线，超 TTL 离线', () {
    final now = DateTime.now().millisecondsSinceEpoch;
    expect(relayPeerIsOnline({'online': 1}, now - 5000), isTrue);
    expect(relayPeerIsOnline({'online': 'yes'}, now - 60000), isFalse);
    expect(relayPeerIsOnline({}, null), isFalse);
  });
}
