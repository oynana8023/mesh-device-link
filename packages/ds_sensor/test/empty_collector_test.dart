import 'package:flutter_test/flutter_test.dart';
import 'package:ds_sensor/ds_sensor.dart';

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
}
