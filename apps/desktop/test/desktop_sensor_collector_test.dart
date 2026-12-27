import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:desktop/desktop_sensor_collector.dart';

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

  test('getTelemetry 回传内存 / CPU / 存储 / 电量时映射为遥测指标', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel((call) => {
            'memory.total': 8 * 1024 * 1024 * 1024,
            'memory.available': 3 * 1024 * 1024 * 1024,
            'cpu.usage': 42.5,
            'cpu.frequency': 3500.0,
            'storage.total': 256.0,
            'storage.used': 120.0,
            'battery.level': 88.0,
          }),
    );

    final metrics = await collector.collect();
    final keys = metrics.map((m) => m.key).toSet();

    expect(
        keys,
        containsAll(<String>[
          'memory.used',
          'memory.available',
          'cpu.usage',
          'storage.total',
          'storage.used',
          'battery.level',
        ]));
    final cpu = metrics.firstWhere((m) => m.key == 'cpu.usage');
    expect(cpu.value, closeTo(42.5, 1e-6));
    final freq = metrics.firstWhere((m) => m.key == 'cpu.frequency');
    expect(freq.value, closeTo(3500.0, 1e-6));
    expect(freq.unit, 'MHz');
  });

  test('getTelemetry 回传热区温度与风扇转速时映射为对应指标', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel((call) => {
            'cpu.temperature': 43.2,
            'fan.speed': 1357,
          }),
    );

    final metrics = await collector.collect();
    final keys = metrics.map((m) => m.key).toSet();

    expect(keys, containsAll(<String>['cpu.temperature', 'fan.speed']));

    final temp = metrics.firstWhere((m) => m.key == 'cpu.temperature');
    expect(temp.value, closeTo(43.2, 1e-6));
    expect(temp.unit, '°C');

    final fan = metrics.firstWhere((m) => m.key == 'fan.speed');
    expect(fan.value, closeTo(1357, 1e-6));
    expect(fan.unit, 'rpm');
  });

  test('getTelemetry 回传网络上下行速率时映射为对应指标', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel((call) => {
            'network.down': 128.5,
            'network.up': 32.0,
          }),
    );

    final metrics = await collector.collect();
    final keys = metrics.map((m) => m.key).toSet();

    expect(keys, containsAll(<String>['network.down', 'network.up']));

    final down = metrics.firstWhere((m) => m.key == 'network.down');
    expect(down.value, closeTo(128.5, 1e-6));
    expect(down.unit, 'KB/s');

    final up = metrics.firstWhere((m) => m.key == 'network.up');
    expect(up.value, closeTo(32.0, 1e-6));
    expect(up.unit, 'KB/s');
  });

  test('getClipboard 回传文本时构造剪贴板条目', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel((call) => {
            'text': 'hello mesh',
            'timestamp': 1700000000000,
          }),
    );

    final entry = await collector.collectClipboard();
    expect(entry, isNotNull);
    expect(entry!.text, 'hello mesh');
    expect(entry.kind, ClipboardKind.text);
    expect(entry.timestamp, 1700000000000);
  });

  test('getClipboard 无文本 / 无引用时返回 null', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel((call) => <String, dynamic>{}),
    );

    expect(await collector.collectClipboard(), isNull);
  });

  test('getBluetooth 回传条目时解析为蓝牙设备，空地址过滤', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel((call) => [
            {
              'name': '耳机',
              'address': 'AA:BB:CC:DD:EE:01',
              'kind': 'headset',
              'connected': true
            },
            {'name': '无地址', 'address': '', 'kind': 'input'},
          ]),
    );

    final devices = await collector.collectBluetooth();
    expect(devices, hasLength(1));
    expect(devices.first.name, '耳机');
    expect(devices.first.kind, BluetoothKind.headset);
    expect(devices.first.connected, isTrue);
  });

  test('getTelemetry 回读运行时长时映射为概要 uptimeMs', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel((call) => {'system.uptime': 3 * 3600 * 1000}),
    );

    final summary = await collector.collectSummary();
    expect(summary.uptimeMs, closeTo(3 * 3600 * 1000, 1e-6));
  });

  test('原生通道无处理者时返回空快照，不抛异常', () async {
    final collector = DesktopSensorCollector(
      channel: buildChannel(null),
    );

    expect(await collector.collect(), isEmpty);
    expect(await collector.collectBluetooth(), isEmpty);
    expect(await collector.collectClipboard(), isNull);
  });
}
