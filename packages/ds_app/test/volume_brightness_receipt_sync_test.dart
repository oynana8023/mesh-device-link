import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// 设置类命令的回执带回真实读数：发送端界面要立刻对齐，不等 5s 遥测。
PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

/// 按固定回执应答的控制通道桩。
class _StubControlChannel extends ControlChannel {
  _StubControlChannel(this.reply);

  final CommandReceipt Function() reply;
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];

  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async {
    sent.add({'command': command.name, ...args});
    return reply();
  }

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
}

MeshRepository _repoWith(CommandReceipt Function() reply) {
  final repo = MeshRepository(
    localDeviceId: 'local',
    channel: _StubControlChannel(reply),
  );
  repo.upsertPeer(
      PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
  return repo;
}

void main() {
  test('调完音量：回执里的实际读数立刻进指标缓存', () async {
    final repo = _repoWith(
      () => CommandReceipt.ok('音量已调整', const {'volume': 42.0}),
    );
    expect(repo.metricValueOf('p1', 'audio.volume'), isNull);

    final receipt =
        await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 40});
    expect(receipt.success, isTrue);

    // 不等下一帧遥测，界面读到的就是「对端实际生效的 42%」。
    expect(repo.metricValueOf('p1', 'audio.volume'), 42.0);
    repo.dispose();
  });

  test('调完亮度：回执读数进指标缓存（0-100 百分比口径）', () async {
    final repo = _repoWith(
      () => CommandReceipt.ok('亮度已调整', const {'brightness': 73.0}),
    );
    await repo.sendCommand(
        'p1', DeviceCommand.displayBrightnessSet, {'brightness': 70});
    expect(repo.metricValueOf('p1', 'display.brightness'), 73.0);
    repo.dispose();
  });

  test('回执没带读数时不改动已有指标（不拿请求值冒充结果）', () async {
    final repo = _repoWith(() => CommandReceipt.ok('音量已调整'));
    repo.pushTelemetry(TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: const [TelemetryMetric(key: 'audio.volume', value: 55)],
    ));
    expect(repo.metricValueOf('p1', 'audio.volume'), 55);

    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 10});
    expect(repo.metricValueOf('p1', 'audio.volume'), 55);
    repo.dispose();
  });

  test('失败回执的 data 不采信', () async {
    final repo = _repoWith(
      () => const CommandReceipt(
        success: false,
        errorCode: 'denied',
        message: '权限不足',
        data: {'volume': 99.0},
      ),
    );
    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 30});
    expect(repo.metricValueOf('p1', 'audio.volume'), isNull);
    repo.dispose();
  });

  test('其它命令的 data 不写进音量 / 亮度指标', () async {
    final repo = _repoWith(
      () => CommandReceipt.ok('ok', const {'volume': 88.0, 'brightness': 88.0}),
    );
    await repo.sendCommand('p1', DeviceCommand.ringPhone, const {});
    expect(repo.metricValueOf('p1', 'audio.volume'), isNull);
    expect(repo.metricValueOf('p1', 'display.brightness'), isNull);
    repo.dispose();
  });

  test('非数字读数忽略，不抛异常', () async {
    final repo = _repoWith(
      () => CommandReceipt.ok('ok', const {'volume': 'loud'}),
    );
    final receipt =
        await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 10});
    expect(receipt.success, isTrue);
    expect(repo.metricValueOf('p1', 'audio.volume'), isNull);
    repo.dispose();
  });

  group('TelemetryStore.mergeMetric', () {
    test('新键追加、老键就地替换，其它指标不动', () {
      final store = TelemetryStore();
      store.pushTelemetry(TelemetryPacket(
        deviceId: 'p1',
        timestamp: 1,
        metrics: const [
          TelemetryMetric(key: 'cpu.usage', value: 12),
          TelemetryMetric(key: 'audio.volume', value: 50, unit: '%'),
        ],
      ));

      store.mergeMetric('p1', 'audio.volume', 33);
      expect(store.metricValueOf('p1', 'audio.volume'), 33);
      // 单位沿用旧读数，不因就地更新而丢。
      final volume =
          store.metricsOf('p1').firstWhere((m) => m.key == 'audio.volume');
      expect(volume.unit, '%');
      expect(store.metricValueOf('p1', 'cpu.usage'), 12);

      store.mergeMetric('p1', 'display.brightness', 80);
      expect(store.metricValueOf('p1', 'display.brightness'), 80);
      expect(store.metricsOf('p1'), hasLength(3));
    });

    test('合入的值也进历史缓冲，趋势图不断点', () {
      final store = TelemetryStore();
      store.pushTelemetry(TelemetryPacket(
        deviceId: 'p1',
        timestamp: 1,
        metrics: const [TelemetryMetric(key: 'audio.volume', value: 50)],
      ));
      store.mergeMetric('p1', 'audio.volume', 20);

      final series = store.seriesOf('p1', 'audio.volume');
      expect(series.values.isEmpty, isFalse);
      expect(series.values.last, 20);
    });
  });
}
