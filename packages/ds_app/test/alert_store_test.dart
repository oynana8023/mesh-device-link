import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/alert/alert_store.dart';

AlertEvent _alert(int timestamp, String peer, String key) => AlertEvent(
      timestamp: timestamp,
      deviceId: peer,
      key: key,
      level: AlertLevel.warning,
      message: 'm-$key',
      value: 1,
    );

void main() {
  test('追加告警最新在前，超容量淘汰最旧', () {
    final store = AlertStore();
    store.add(_alert(1, 'p1', 'cpu'));
    store.add(_alert(2, 'p1', 'mem'));

    expect(store.alerts.first.timestamp, 2);
    expect(store.alerts.last.timestamp, 1);

    for (var i = 3; i <= maxAlertEntries + 1; i++) {
      store.add(_alert(i, 'p1', 'k$i'));
    }
    expect(store.alerts.length, maxAlertEntries);
    expect(store.alerts.any((e) => e.timestamp == 1), isFalse);
  });

  test('冷却标记写入与读取', () {
    final store = AlertStore();
    expect(store.lastAlertAt('p1:cpu:90'), isNull);
    store.markAlerted('p1:cpu:90', 1000);
    expect(store.lastAlertAt('p1:cpu:90'), 1000);
  });

  test('removePeer 清该对端告警与冷却项，其他对端保留', () {
    final store = AlertStore();
    store.add(_alert(1, 'p1', 'cpu'));
    store.add(_alert(2, 'p2', 'mem'));
    store.markAlerted('p1:cpu:90', 1000);
    store.markAlerted('p2:mem:80', 2000);

    store.removePeer('p1');

    expect(store.alerts.single.deviceId, 'p2');
    expect(store.lastAlertAt('p1:cpu:90'), isNull);
    expect(store.lastAlertAt('p2:mem:80'), 2000);
  });

  test('clearCooldown 只清冷却，保留告警列表', () {
    final store = AlertStore();
    store.add(_alert(1, 'p1', 'cpu'));
    store.markAlerted('p1:cpu:90', 1000);

    store.clearCooldown();

    expect(store.lastAlertAt('p1:cpu:90'), isNull);
    expect(store.alerts.single.deviceId, 'p1');
  });

  test('同键冷却重复标记覆盖为最新时间', () {
    final store = AlertStore();
    store.markAlerted('p1:cpu:90', 1000);
    store.markAlerted('p1:cpu:90', 3000);
    expect(store.lastAlertAt('p1:cpu:90'), 3000);
  });

  test('告警列表返回不可变视图，外部修改抛错', () {
    final store = AlertStore();
    store.add(_alert(1, 'p1', 'cpu'));
    expect(
      () => store.alerts.add(_alert(2, 'p1', 'mem')),
      throwsUnsupportedError,
    );
  });

  test('removePeer 前缀以冒号分隔，不误删 p10 冷却项', () {
    final store = AlertStore();
    store.add(_alert(1, 'p1', 'cpu'));
    store.add(_alert(2, 'p10', 'mem'));
    store.markAlerted('p1:cpu:90', 1000);
    store.markAlerted('p10:mem:80', 2000);

    store.removePeer('p1');

    expect(store.alerts.single.deviceId, 'p10');
    expect(store.lastAlertAt('p1:cpu:90'), isNull);
    expect(store.lastAlertAt('p10:mem:80'), 2000);
  });
}
