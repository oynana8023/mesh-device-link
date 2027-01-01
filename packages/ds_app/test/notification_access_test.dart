import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: home,
    );

/// 只回「通知使用权」两条桥方法的桩桥，其余方法如实报未实现。
MethodChannel _bridge({
  required Object? enabledReply,
  Object? openReply = true,
  List<String>? recorded,
  bool throwOnQuery = false,
  bool throwOnOpen = false,
}) {
  const channelName = 'devicemesh/notify-access';
  final channel = const MethodChannel(channelName);
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    recorded?.add(call.method);
    if (call.method == 'isNotificationAccessEnabled') {
      if (throwOnQuery) throw PlatformException(code: 'boom');
      return enabledReply;
    }
    if (call.method == 'openNotificationSettings') {
      if (throwOnOpen) throw PlatformException(code: 'boom');
      return openReply;
    }
    return null;
  });
  return channel;
}

MeshRepository _repo(MethodChannel channel, {bool withBridge = true}) =>
    MeshRepository(
      localDeviceId: 'local',
      platform: AppPlatformKind.mobile,
      channel: _NullChannel(),
      platformBridge: withBridge ? channel : null,
    );

class _NullChannel extends ControlChannel {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('通知使用权查询', () {
    test('原生回 true / false 时如实转达', () async {
      expect(
        await _repo(_bridge(enabledReply: true)).notificationAccessEnabled(),
        isTrue,
      );
      expect(
        await _repo(_bridge(enabledReply: false)).notificationAccessEnabled(),
        isFalse,
      );
    });

    test('原生回 map 形态也认（{enabled: false}）', () async {
      final repo = _repo(_bridge(enabledReply: {'enabled': false}));
      expect(await repo.notificationAccessEnabled(), isFalse);
    });

    test('桥调用抛异常时按「无需该权限」回落 true，不把功能误判为坏', () async {
      final repo = _repo(_bridge(enabledReply: true, throwOnQuery: true));
      expect(await repo.notificationAccessEnabled(), isTrue);
    });

    test('没有平台桥（桌面 / 测试）时直接回 true', () async {
      final repo = _repo(_bridge(enabledReply: false), withBridge: false);
      expect(await repo.notificationAccessEnabled(), isTrue);
    });
  });

  group('跳系统通知设置', () {
    test('成功拉起回 true，异常回 false', () async {
      final recorded = <String>[];
      final ok = _repo(_bridge(enabledReply: false, recorded: recorded));
      expect(await ok.openNotificationSettings(), isTrue);
      expect(recorded, contains('openNotificationSettings'));

      final broken = _repo(_bridge(enabledReply: false, throwOnOpen: true));
      expect(await broken.openNotificationSettings(), isFalse);
    });

    test('桥回 false（系统拒绝）时如实回 false', () async {
      final repo = _repo(_bridge(enabledReply: false, openReply: false));
      expect(await repo.openNotificationSettings(), isFalse);
    });
  });

  group('设置页通知使用权卡', () {
    testWidgets('未授权时给出「未授权」文案与跳转按钮', (tester) async {
      final repo = _repo(_bridge(enabledReply: false));
      await tester.pumpWidget(
        _app(Scaffold(body: SettingsPage(repository: repo))),
      );
      await tester.pumpAndSettle();

      expect(find.text('通知使用权'), findsOneWidget);
      expect(find.textContaining('未授权'), findsOneWidget);
      expect(find.text('去系统设置开启'), findsOneWidget);
      repo.dispose();
    });

    testWidgets('已授权时只留状态行，不摆空按钮', (tester) async {
      final repo = _repo(_bridge(enabledReply: true));
      await tester.pumpWidget(
        _app(Scaffold(body: SettingsPage(repository: repo))),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('已授权'), findsOneWidget);
      expect(find.text('去系统设置开启'), findsNothing);
      repo.dispose();
    });

    testWidgets('点按钮会真的去调原生跳转', (tester) async {
      final recorded = <String>[];
      final repo = _repo(_bridge(enabledReply: false, recorded: recorded));
      await tester.pumpWidget(
        _app(Scaffold(body: SettingsPage(repository: repo))),
      );
      await tester.pumpAndSettle();

      final button = find.text('去系统设置开启');
      // 这张卡在设置页靠下，先滚进视口再点，否则 tap 落在屏幕外。
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pump();
      expect(recorded, contains('openNotificationSettings'));
      // 收尾：点完还有一次 300ms 延时刷新，pump 掉避免挂起定时器告警。
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      repo.dispose();
    });
  });
}
