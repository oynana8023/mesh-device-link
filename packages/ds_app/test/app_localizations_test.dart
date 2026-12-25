import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';

void main() {
  group('AppLocale.resolve', () {
    test('en 解析为英文，其余与 null 回落中文', () {
      expect(AppLocaleX.resolve(const Locale('en')), AppLocale.en);
      expect(AppLocaleX.resolve(const Locale('zh')), AppLocale.zh);
      expect(AppLocaleX.resolve(const Locale('ja')), AppLocale.zh);
      expect(AppLocaleX.resolve(null), AppLocale.zh);
    });
  });

  group('AppLocale.fromStorage', () {
    test('zh/en 解析为对应条目，空值与未知值返回 null（跟随系统）', () {
      expect(AppLocaleX.fromStorage('zh'), AppLocale.zh);
      expect(AppLocaleX.fromStorage('en'), AppLocale.en);
      expect(AppLocaleX.fromStorage(''), isNull);
      expect(AppLocaleX.fromStorage(null), isNull);
      expect(AppLocaleX.fromStorage('ja'), isNull);
    });

    test('localeFromStorage 跟随系统时返回 null', () {
      expect(localeFromStorage('en'), const Locale('en'));
      expect(localeFromStorage(''), isNull);
      expect(localeFromStorage(null), isNull);
    });
  });

  group('delegate', () {
    const delegate = AppLocalizationsDelegate();

    test('isSupported 仅认可 zh / en', () {
      expect(delegate.isSupported(const Locale('zh')), isTrue);
      expect(delegate.isSupported(const Locale('en')), isTrue);
      expect(delegate.isSupported(const Locale('ja')), isFalse);
    });

    test('load 同步产出 AppLocalizations', () async {
      final result = await delegate.load(const Locale('en'));
      expect(result, isA<AppLocalizations>());
      expect(result.strings.navOverview, 'Overview');
    });
  });

  group('字典语言取值', () {
    test('英文覆盖项取英文，中文回落静态文案', () {
      final en = AppLocalizations(const Locale('en')).strings;
      expect(en.navDevices, 'Devices');
      expect(en.cancel, 'Cancel');
      expect(en.deviceConnected, 'Connected');

      final zh = AppLocalizations(const Locale('zh')).strings;
      expect(zh.navOverview, '概览');
      expect(zh.cancel, '取消');
      expect(zh.deviceConnected, '已连接');

      // 地址/URL 占位示例为格式样例，中英一致，不随语言翻译。
      expect(en.relayUrlHint, 'http://192.168.1.10:8760');
      expect(zh.relayUrlHint, 'http://192.168.1.10:8760');
      expect(en.manualConnectHint, '192.168.1.20:37022');
      expect(zh.manualConnectHint, '192.168.1.20:37022');
      expect(zh.idEllipsis('1234567890'), '12345678…');

      expect(en.peerStoppedStream, 'Peer stopped stream');
      expect(zh.peerStoppedStream, '对端停止串流');
      expect(en.streamRestarting, 'Restarting stream');
      expect(zh.streamRestarting, '重新发起串流');
      expect(en.userStoppedStream, 'Stream stopped by user');
      expect(zh.userStoppedStream, '用户停止串流');
      expect(en.mediaChannelFailed('boom'), 'Media channel setup failed: boom');
      expect(zh.mediaChannelFailed('boom'), '媒体通道建立失败：boom');

      expect(
          en.cmdTimeout, 'Receipt timed out (10s), peer may be unresponsive');
      expect(zh.cmdTimeout, '回执超时（10 秒），对端可能无响应');
      expect(en.cmdDenied,
          'Permission denied: control authorization not granted yet');
      expect(zh.cmdDenied, '权限不足：尚未获得对应控制授权');
      expect(en.cmdUnsupported,
          'This operation is not supported on the current platform');
      expect(zh.cmdUnsupported, '当前平台不支持该操作');
      expect(en.cmdInvalidArg('x'), 'Invalid argument: x');
      expect(zh.cmdInvalidArg('x'), '参数无效：x');
      expect(en.cmdFail('x'), 'Operation failed: x');
      expect(zh.cmdFail('x'), '操作失败：x');

      expect(en.sectionHardware, 'Hardware');
      expect(zh.sectionHardware, '硬件信息');
      expect(en.hwProcessor, 'Processor');
      expect(zh.hwProcessor, '处理器');
      expect(en.hwFieldModel, 'Model');
      expect(zh.hwFieldModel, '型号');
      expect(en.hwKindWifi, 'Wi-Fi');
      expect(zh.hwKindWifi, '无线网络');
      expect(en.hwMonitor, 'Display');
      expect(zh.hwMonitor, '显示器');
      expect(en.hwFieldResolution, 'Resolution');
      expect(zh.hwFieldResolution, '分辨率');
      expect(en.hwFieldHealth, 'Health');
      expect(zh.hwFieldHealth, '健康');
      expect(en.hwFieldKernel, 'Kernel');
      expect(zh.hwFieldKernel, '内核版本');
      expect(en.primaryTag, 'Primary');
      expect(zh.primaryTag, '主屏');
      expect(en.hwEmpty, 'Hardware info unavailable');
      expect(zh.hwEmpty, '硬件信息待采集');
    });
  });

  testWidgets('语言切换后文案随动', (tester) async {
    Widget probe(BuildContext context) => Text(
          AppLocalizations.of(context).strings.navAlerts,
          textDirection: TextDirection.ltr,
        );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      home: Scaffold(body: Builder(builder: probe)),
    ));
    expect(find.text('Alerts'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      home: Scaffold(body: Builder(builder: probe)),
    ));
    expect(find.text('告警'), findsOneWidget);
  });
}
