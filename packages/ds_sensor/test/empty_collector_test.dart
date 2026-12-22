import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_sensor/ds_sensor.dart';

/// 最小采集器：只覆写核心快照 / 能力键，其余采集系列走抽象默认实现。
class _MinimalCollector extends SensorCollector {
  @override
  Future<List<TelemetryMetric>> collect() async => const [];

  @override
  List<String> supportedKeys() => const ['cpu'];
}

void main() {
  test('空采集器不编造读数：快照 / 键 / 各采集系列均为空或 null', () async {
    const collector = EmptySensorCollector();

    expect(await collector.collect(), isEmpty);
    expect(collector.supportedKeys(), isEmpty);
    expect(await collector.collectProcesses(), isEmpty);
    expect(await collector.collectBluetooth(), isEmpty);
    expect(await collector.collectNotifications(), isEmpty);
    expect(await collector.collectClipboard(), isNull);
    expect(await collector.collectMediaState(), isNull);
  });

  test('抽象默认实现：未覆写的采集系列回落空列表 / null，不抛异常', () async {
    final collector = _MinimalCollector();

    expect(await collector.collect(), isEmpty);
    expect(collector.supportedKeys(), ['cpu']);
    expect(await collector.collectProcesses(), isEmpty);
    expect(await collector.collectBluetooth(), isEmpty);
    expect(await collector.collectNotifications(), isEmpty);
    expect(await collector.collectClipboard(), isNull);
    expect(await collector.collectMediaState(), isNull);
  });
}
