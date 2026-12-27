import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/android_sensor_collector.dart';

class _FakeMessenger implements BinaryMessenger {
  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {}

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async => null;

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const codec = StandardMethodCodec();

  MethodChannel buildChannel(Object? Function(MethodCall call)? handler) {
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel = MethodChannel('com.devicemesh/control', codec, messenger);
    messenger.setMockMessageHandler('com.devicemesh/control', (message) async {
      if (handler == null) return null;
      final call = codec.decodeMethodCall(message);
      return codec.encodeSuccessEnvelope(handler(call));
    });
    return channel;
  }

  test('getTelemetry 回传温度 / 电压 / 电流 / 功耗时映射为对应指标', () async {
    final collector = AndroidSensorCollector(
      channel: buildChannel((call) => {
            'cpu.temperature': 41.5,
            'gpu.temperature': 39.0,
            'mainboard.temperature': 35.2,
            'system.voltage': 3.85,
            'system.current': 1.2,
            'battery.power': 4.62,
          }),
    );

    final metrics = await collector.collect();
    final keys = metrics.map((m) => m.key).toSet();

    expect(
        keys,
        containsAll(<String>[
          'cpu.temperature',
          'gpu.temperature',
          'mainboard.temperature',
          'system.voltage',
          'system.current',
          'battery.power',
        ]));

    final voltage = metrics.firstWhere((m) => m.key == 'system.voltage');
    expect(voltage.value, closeTo(3.85, 1e-6));
    expect(voltage.unit, 'V');

    final current = metrics.firstWhere((m) => m.key == 'system.current');
    expect(current.value, closeTo(1.2, 1e-6));
    expect(current.unit, 'A');

    final power = metrics.firstWhere((m) => m.key == 'battery.power');
    expect(power.value, closeTo(4.62, 1e-6));
    expect(power.unit, 'W');
  });

  test('getTelemetry 回读运行时长时映射为概要 uptimeMs', () async {
    final collector = AndroidSensorCollector(
      channel: buildChannel((call) => {'system.uptime': 7200000}),
    );

    final summary = await collector.collectSummary();
    expect(summary.uptimeMs, closeTo(7200000, 1e-6));
  });

  test('原生通道无处理者时返回空快照，不抛异常', () async {
    final collector = AndroidSensorCollector(channel: buildChannel(null));

    expect(await collector.collect(), isEmpty);
  });
}
