import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/telemetry/telemetry_store.dart';

TelemetryPacket _packet(String peer, int timestamp) => TelemetryPacket(
      deviceId: peer,
      timestamp: timestamp,
      metrics: [
        const TelemetryMetric(key: 'cpu.usage', value: 30, unit: '%'),
        const TelemetryMetric(key: 'mem.mb', value: 512),
      ],
    );

void main() {
  test('pushTelemetry 写指标、标记已见并追加历史缓冲', () {
    final store = TelemetryStore();
    store.pushTelemetry(_packet('p1', 1000));

    expect(store.hasTelemetrySeen('p1'), isTrue);
    expect(store.metricsOf('p1').length, 2);
    expect(store.metricsOf('p1').first.key, 'cpu.usage');
    expect(store.seriesOf('p1', 'cpu.usage').points.length, 1);
    expect(store.hasTelemetrySeen('p2'), isFalse);
  });

  test('进程/蓝牙按对端替换，空态返回空列表', () {
    final store = TelemetryStore();
    expect(store.processesOf('p1'), isEmpty);
    expect(store.bluetoothOf('p1'), isEmpty);

    store.replaceProcesses('p1', const [
      ProcessEntry(
          name: 'app', pid: 1, cpuPercent: 1, memoryMb: 1, foreground: true),
    ]);
    store.replaceBluetooth('p1', const []);

    expect(store.processesOf('p1').single.name, 'app');
    expect(store.bluetoothOf('p1'), isEmpty);
  });

  test('removePeer 清空该对端全部遥测缓存', () {
    final store = TelemetryStore();
    store.pushTelemetry(_packet('p1', 1000));
    store.replaceProcesses('p1', const [
      ProcessEntry(
          name: 'app', pid: 1, cpuPercent: 1, memoryMb: 1, foreground: true),
    ]);
    store.pushTelemetry(_packet('p2', 2000));

    store.removePeer('p1');

    expect(store.hasTelemetrySeen('p1'), isFalse);
    expect(store.metricsOf('p1'), isEmpty);
    expect(store.processesOf('p1'), isEmpty);
    expect(store.seriesOf('p1', 'cpu.usage').points, isEmpty);
    // 其他对端保留。
    expect(store.hasTelemetrySeen('p2'), isTrue);
  });
}
