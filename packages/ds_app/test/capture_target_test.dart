import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

class _StubChannel extends ControlChannel {
  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async =>
      CommandReceipt.ok();

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
}

PeerSession _peer({
  DeviceType type = DeviceType.windows,
  HardwareInfo? hardware,
}) =>
    PeerSession(
      device: PeerDevice(
        deviceId: 'peer-1',
        info: DeviceInfo(
          deviceId: 'peer-1',
          displayName: type == DeviceType.windows ? 'Windows 电脑' : '手机',
          type: type,
          systemVersion: '',
        ),
        online: true,
        permissions: PermissionSet.defaults(),
        hardware: hardware,
      ),
      status: ConnectionStatus.connected,
    );

HardwareInfo _hardware(List<MonitorSpec> monitors) =>
    HardwareInfo(monitors: monitors);

const _primary = MonitorSpec(
  modelName: 'H15F8[SKG1502]',
  name: '通用即插即用监视器',
  widthPx: 1920,
  heightPx: 1080,
  primary: true,
);

const _secondary = MonitorSpec(
  modelName: '',
  name: 'DELL U2419H',
  widthPx: 2560,
  heightPx: 1440,
);

MeshRepository _repo() =>
    MeshRepository(localDeviceId: 'local', channel: _StubChannel());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('对端显示器清单', () {
    test('没配对时 sessionOf / peerMonitors 都回空，不编造屏数', () {
      final repo = _repo();
      expect(repo.sessionOf('peer-1'), isNull);
      expect(repo.peerMonitors('peer-1'), isEmpty);
      repo.dispose();
    });

    test('对端上报了硬件快照就按顺序给出显示器', () {
      final repo = _repo();
      repo.upsertPeer(_peer(hardware: _hardware(const [_primary, _secondary])));
      final monitors = repo.peerMonitors('peer-1');
      expect(monitors.length, 2);
      expect(monitors[0].modelName, 'H15F8[SKG1502]');
      expect(monitors[1].name, 'DELL U2419H');
      expect(repo.sessionOf('peer-1')?.device.info.type, DeviceType.windows);
      repo.dispose();
    });
  });

  group('投屏采集目标', () {
    test('设屏序号写审计，负数归一化成自动', () {
      final repo = _repo();
      expect(repo.monitorIndexForCapture, -1);

      repo.setMonitorIndexForCapture(1);
      expect(repo.monitorIndexForCapture, 1);
      expect(repo.audits.first.action, 'capture.monitor');
      expect(repo.audits.first.summary, contains('第 2 块屏'));

      repo.setMonitorIndexForCapture(-5);
      expect(repo.monitorIndexForCapture, -1);
      expect(repo.audits.first.action, 'capture.monitor');
      expect(repo.audits.first.summary, contains('自动'));
      repo.dispose();
    });

    test('同值重复设置不再写审计', () {
      final repo = _repo();
      repo.setMonitorIndexForCapture(0);
      final after = repo.audits.length;
      repo.setMonitorIndexForCapture(0);
      expect(repo.audits.length, after);
      repo.dispose();
    });

    test('光标开关写审计，同值不重复', () {
      final repo = _repo();
      expect(repo.includeCursorInCapture, isTrue);

      repo.setIncludeCursorInCapture(false);
      expect(repo.includeCursorInCapture, isFalse);
      expect(repo.audits.first.action, 'capture.cursor');
      expect(repo.audits.first.summary, contains('不再合成'));

      final after = repo.audits.length;
      repo.setIncludeCursorInCapture(false);
      expect(repo.audits.length, after);
      repo.dispose();
    });
  });

  group('采集目标入口', () {
    test('入口只对电脑开放：手机对端不出这一行', () {
      final repo = _repo();
      repo.upsertPeer(_peer(type: DeviceType.android));
      expect(captureTargetAvailable(repo, 'peer-1'), isFalse);
      repo.dispose();
    });
  });

  group('采集目标卡片', () {
    Future<void> pumpEntry(WidgetTester tester, MeshRepository repo) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CaptureTargetEntry(repository: repo, peerId: 'peer-1'),
        ),
      ));
    }

    testWidgets('没有硬件快照时显示自动选屏', (tester) async {
      final repo = _repo();
      repo.upsertPeer(_peer());
      await pumpEntry(tester, repo);
      expect(find.textContaining('自动（主屏）'), findsOneWidget);
      expect(find.text('合成鼠标指针'), findsOneWidget);
      repo.dispose();
    });

    testWidgets('有显示器清单时按序号显示型号与分辨率', (tester) async {
      final repo = _repo();
      repo.upsertPeer(_peer(hardware: _hardware(const [_primary, _secondary])));
      repo.setMonitorIndexForCapture(1);
      await pumpEntry(tester, repo);
      expect(find.textContaining('#2'), findsOneWidget);
      expect(find.textContaining('DELL U2419H'), findsOneWidget);
      expect(find.textContaining('2560×1440'), findsOneWidget);
      repo.dispose();
    });

    testWidgets('记住的序号超出清单时如实标注不在清单', (tester) async {
      final repo = _repo();
      repo.upsertPeer(_peer(hardware: _hardware(const [_primary])));
      repo.setMonitorIndexForCapture(3);
      await pumpEntry(tester, repo);
      expect(find.textContaining('不在当前清单'), findsOneWidget);
      repo.dispose();
    });

    testWidgets('对话框列出「自动 + 每块屏」，选中后写回仓库', (tester) async {
      final repo = _repo();
      repo.upsertPeer(_peer(hardware: _hardware(const [_primary, _secondary])));
      await pumpEntry(tester, repo);

      await tester.tap(find.textContaining('投屏画面'));
      await tester.pumpAndSettle();
      // 自动 + 两块屏 = 3 个选项。
      expect(find.textContaining('自动（主屏）'), findsWidgets);
      expect(find.textContaining('DELL U2419H'), findsWidgets);

      await tester.tap(find.textContaining('DELL U2419H').last);
      await tester.pumpAndSettle();
      expect(repo.monitorIndexForCapture, 1);
      expect(repo.audits.first.action, 'capture.monitor');
      repo.dispose();
    });

    testWidgets('点光标开关直接改仓库状态', (tester) async {
      final repo = _repo();
      repo.upsertPeer(_peer());
      await pumpEntry(tester, repo);
      await tester.tap(find.text('合成鼠标指针'));
      await tester.pumpAndSettle();
      expect(repo.includeCursorInCapture, isFalse);
      repo.dispose();
    });
  });

  group('摄像头朝向', () {
    test('只认 front / back，其余按后置，写审计且同值不重复', () {
      final repo = _repo();
      expect(repo.cameraFacing, 'back');

      repo.setCameraFacing('front');
      expect(repo.cameraFacing, 'front');
      expect(repo.audits.first.action, 'capture.facing');
      expect(repo.audits.first.summary, contains('前置'));

      final after = repo.audits.length;
      repo.setCameraFacing('front');
      expect(repo.audits.length, after);

      repo.setCameraFacing('whatever');
      expect(repo.cameraFacing, 'back');
      expect(repo.audits.first.summary, contains('后置'));
      repo.dispose();
    });

    testWidgets('启动摄像头把 facing 交给原生，改朝向后重开跟着变', (tester) async {
      const channelName = 'devicemesh/camera-facing';
      final channel = const MethodChannel(channelName);
      final recorded = <Map<String, dynamic>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recorded.add({
          'method': call.method,
          'args': (call.arguments as Map?)?.cast<String, dynamic>() ?? {},
        });
        return true;
      });

      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubChannel(),
        platformBridge: channel,
      );
      repo.upsertPeer(_peer());

      Future<void> startCamera() => repo.startPeripheral(
            role: PeripheralRole.camera,
            direction: PeripheralStreamDirection.source,
            videoSpec: const VideoStreamSpec(encoding: VideoEncoding.mjpeg),
            peerId: 'peer-1',
          );

      await startCamera();
      final first =
          recorded.firstWhere((e) => e['method'] == 'startCameraCapture');
      expect((first['args'] as Map)['facing'], 'back');

      repo.setCameraFacing('front');
      await repo.stopPeripheral(peerId: 'peer-1', role: PeripheralRole.camera);
      await startCamera();
      final last = recorded
          .where((e) => e['method'] == 'startCameraCapture')
          .last['args'] as Map;
      expect(last['facing'], 'front');
      repo.dispose();
    });

    test('入口只在本机是手机时出现', () {
      final repo = _repo();
      repo.upsertPeer(_peer());
      // 测试环境 defaultTargetPlatform 是 android，但没有本机能力声明 → 不露。
      expect(cameraFacingAvailable(repo, 'peer-1'), isFalse);
      repo.dispose();
    });
  });
}
