import 'package:ds_app/ds_app.dart';
import 'package:ds_app/widgets/inbound_consent_gate.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

PeerDevice _peer() => PeerDevice(
      deviceId: 'p1',
      info: DeviceInfo(
        deviceId: 'p1',
        displayName: '我的电脑',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

/// 造一条「对端要征用本机麦克风」的入站命令，把会话落到待接纳态。
Future<void> _requestMic(
  MeshRepository repo, {
  String sessionId = 'ps-1',
}) async {
  await repo.handleInboxMessage({
    'from': 'p1',
    'kind': MeshMessageKind.command,
    'payload': {
      'command': DeviceCommand.peripheralStart.name,
      'requestId': 'in-1',
      'args': {
        'peripheral': PeripheralRole.microphone.name,
        'direction': PeripheralStreamDirection.source.name,
        'sessionId': sessionId,
      },
    },
  });
}

Future<MeshRepository> _repoWithRequest() async {
  final repo = MeshRepository(localDeviceId: 'local');
  repo.upsertPeer(
      PeerSession(device: _peer(), status: ConnectionStatus.connected));
  repo.grantPermission('p1', Permission.controlPeripheral);
  await _requestMic(repo);
  return repo;
}

void main() {
  testWidgets('待接纳的入站外设会主动弹窗，点「同意」后会话进入已接受', (tester) async {
    final repo = await _repoWithRequest();
    expect(repo.pendingInboundPeripherals, hasLength(1));

    await tester.pumpWidget(MaterialApp(
      home: InboundConsentGate(repository: repo, child: const SizedBox()),
    ));
    // 首帧后补捞一次 + 弹窗自身一帧。
    await tester.pump();
    await tester.pump();

    expect(find.text('外设使用请求'), findsOneWidget);
    await tester.tap(find.text('同意'));
    await tester.pumpAndSettle();

    final session = repo.peripheralSessionOf('p1', PeripheralRole.microphone);
    expect(session?.consent, PeripheralConsent.accepted);
    // 同一会话不再重复弹。
    expect(repo.pendingInboundPeripherals, isEmpty);
    repo.dispose();
  });

  testWidgets('点「拒绝」回停止信令，不进入协商', (tester) async {
    final repo = await _repoWithRequest();
    await tester.pumpWidget(MaterialApp(
      home: InboundConsentGate(repository: repo, child: const SizedBox()),
    ));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('拒绝'));
    await tester.pumpAndSettle();

    final session = repo.peripheralSessionOf('p1', PeripheralRole.microphone);
    expect(session?.consent, PeripheralConsent.rejected);
    expect(repo.pendingInboundPeripherals, isEmpty);
    repo.dispose();
  });

  testWidgets('没有待接纳会话时不弹窗', (tester) async {
    final repo = MeshRepository(localDeviceId: 'local');
    await tester.pumpWidget(MaterialApp(
      home: InboundConsentGate(repository: repo, child: const SizedBox()),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    repo.dispose();
  });
}
