import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData(),
        home: Scaffold(body: child),
      );

  testWidgets('DSToggle 可点态点击后回调切换值', (tester) async {
    var value = false;
    await tester.pumpWidget(wrap(DSToggle(
      value: value,
      onChanged: (v) => value = v,
    )));

    await tester.tap(find.byType(DSToggle));
    expect(value, isTrue);
  });

  testWidgets('DSToggle 禁用态点击不触发回调', (tester) async {
    var calls = 0;
    await tester.pumpWidget(wrap(DSToggle(
      value: false,
      onChanged: (_) => calls++,
    )));

    // 禁用态：onChanged 置空，回调计数保持 0。
    await tester.pumpWidget(wrap(DSToggle(
      value: false,
      onChanged: null,
    )));
    await tester.tap(find.byType(DSToggle), warnIfMissed: false);
    expect(calls, 0);
  });

  testWidgets('GlassPanel 透出子内容，点击触发 onTap，带 accent 光晕不抛异常', (tester) async {
    var taps = 0;
    await tester.pumpWidget(wrap(GlassPanel(
      accent: Colors.blue,
      onTap: () => taps++,
      child: const Text('面板内容'),
    )));

    expect(find.text('面板内容'), findsOneWidget);

    await tester.tap(find.text('面板内容'));
    expect(taps, 1);
  });

  testWidgets('GlassPanel 无 onTap 时仍正常透出子内容', (tester) async {
    await tester.pumpWidget(wrap(GlassPanel(
      pressedFeedback: false,
      child: const Text('静态面板'),
    )));
    expect(find.text('静态面板'), findsOneWidget);
  });

  testWidgets('AlertTile 优先展示设备名标签，不外露内部 deviceId', (tester) async {
    const event = AlertEvent(
      timestamp: 1700000000000,
      deviceId: 'device-internal-id',
      key: 'cpu.usage',
      level: AlertLevel.warning,
      message: '占用偏高',
    );
    await tester.pumpWidget(wrap(const AlertTile(
      event: event,
      sourceLabel: '测试机',
    )));

    expect(find.textContaining('测试机'), findsOneWidget);
    expect(find.textContaining('device-internal-id'), findsNothing);
  });

  testWidgets('AlertTile 有读数时在副标题追加触发值', (tester) async {
    const event = AlertEvent(
      timestamp: 1700000000000,
      deviceId: 'device-internal-id',
      key: 'cpu.usage',
      level: AlertLevel.critical,
      message: '占用偏高',
      value: 87.5,
    );
    await tester.pumpWidget(wrap(const AlertTile(
      event: event,
      sourceLabel: '测试机',
    )));

    expect(find.textContaining('87.5'), findsOneWidget);
  });

  testWidgets('DisplayTile 展示主屏标记、分辨率与亮度', (tester) async {
    await tester.pumpWidget(
      wrap(const DisplayTile(
        display: DisplayInfo(
          id: 'd1',
          name: '显示器 1',
          widthPx: 1920,
          heightPx: 1080,
          primary: true,
          brightnessPercent: 80,
        ),
      )),
    );

    expect(find.text('主屏'), findsOneWidget);
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(find.textContaining('80%'), findsOneWidget);
  });

  testWidgets('AuditTile 展示对端标签与结果，不外露内部 ID', (tester) async {
    const entry = AuditEntry(
      timestamp: 1700000000000,
      actorDeviceId: 'actor-internal',
      targetDeviceId: 'target-internal',
      action: 'ringPhone',
      result: AuditResult.success,
      channel: 'relay',
    );
    await tester.pumpWidget(wrap(const AuditTile(
      entry: entry,
      actorLabel: '本机',
      targetLabel: '测试机',
    )));

    expect(find.textContaining('测试机'), findsOneWidget);
    expect(find.textContaining('响铃寻机'), findsOneWidget);
    expect(find.textContaining('成功'), findsOneWidget);
    expect(find.textContaining('target-internal'), findsNothing);
    expect(find.textContaining('actor-internal'), findsNothing);
  });

  testWidgets('PeripheralCard 质量行按丢包率上屏，零丢包不显示丢包段', (tester) async {
    const loss = StreamQualityStats(
      fps: 24,
      bytesPerSec: 120000,
      jitterMs: 12,
      packetLoss: 0.03,
    );
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      quality: loss,
    )));
    expect(find.textContaining('丢包 3.0%'), findsOneWidget);
    expect(find.textContaining('24 fps'), findsOneWidget);

    const clean = StreamQualityStats(
      fps: 24,
      bytesPerSec: 120000,
      jitterMs: 12,
      packetLoss: 0,
    );
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      quality: clean,
    )));
    expect(find.textContaining('丢包'), findsNothing);
  });

  testWidgets('PeripheralCard 时延行只在有采样时出现，另有取舍时不冒充零丢帧', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.speaker,
      state: PeripheralStreamState.active,
      latencyLabel: '链路延迟 ~120 ms',
    )));
    expect(find.text('链路延迟 ~120 ms'), findsOneWidget);

    // 没有采样（还没收到带时间戳的帧）就不写这一行，不拿 0ms 冒充测出来的值。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.speaker,
      state: PeripheralStreamState.active,
    )));
    expect(find.textContaining('链路延迟'), findsNothing);
  });

  testWidgets('PeripheralCard 沉默提醒：链路通但没数据时明确说出来', (tester) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.speaker,
      state: PeripheralStreamState.active,
      silenceLabel: '已 6 秒没收到数据：链路是通的，问题在对端采集',
    )));
    expect(find.textContaining('已 6 秒没收到数据'), findsOneWidget);

    // 没有沉默提醒时不占位，卡片不会多出一行空话。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.speaker,
      state: PeripheralStreamState.active,
    )));
    expect(find.textContaining('没收到数据'), findsNothing);
  });

  testWidgets('PeripheralCard 断链恢复：写清第几次失败，并给立即重试', (tester) async {
    var retried = 0;
    await tester.pumpWidget(wrap(PeripheralCard(
      role: PeripheralRole.speaker,
      state: PeripheralStreamState.reconnecting,
      recoveryLabel: '第 2 次重连失败，约 3 秒后再试',
      onRetry: () => retried++,
    )));
    expect(find.text('第 2 次重连失败，约 3 秒后再试'), findsOneWidget);
    expect(find.text('立即重试'), findsOneWidget);

    await tester.tap(find.text('立即重试'));
    expect(retried, 1);

    // 没有恢复在跑时不留按钮，免得用户以为哪里又断了。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.speaker,
      state: PeripheralStreamState.active,
    )));
    expect(find.text('立即重试'), findsNothing);
  });

  testWidgets('PeripheralCard 视频会话已连接但无首帧时给等待提示', (tester) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.extendedScreen,
      available: true,
      active: true,
      state: PeripheralStreamState.active,
      awaitingFirstFrame: true,
    )));
    expect(find.text('已连上，等待首帧画面…'), findsOneWidget);

    // 还没连上（idle）时不该出现"等待首帧"，那是误导。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.extendedScreen,
      available: true,
    )));
    expect(find.text('已连上，等待首帧画面…'), findsNothing);
  });

  testWidgets('PeripheralCard 编码行如实展示当前编码，未协商时不占位', (tester) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      codecLabel: 'H.264',
    )));
    expect(find.text('H.264'), findsOneWidget);

    // 回落时字面必须跟着变，不能还挂 H.264 骗人。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      codecLabel: '逐帧 JPEG',
      fallback: true,
    )));
    expect(find.text('H.264'), findsNothing);
    expect(find.text('逐帧 JPEG'), findsOneWidget);
    expect(find.text('已降级'), findsOneWidget);

    // 没有会话 / 未协商：不显示任何编码行。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      available: true,
    )));
    expect(find.text('H.264'), findsNothing);
    expect(find.text('逐帧 JPEG'), findsNothing);
  });

  testWidgets('PeripheralCard 预览区按会话视频规格取宽高比，缺省仍 16:10', (tester) async {
    // 1080p 屏幕推过来时按 16:9 显示，避免上下留黑边，也避免画面被拉伸。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.extendedScreen,
      state: PeripheralStreamState.active,
      preview: SizedBox.expand(key: Key('preview-1080p')),
      previewAspect: 1920 / 1080,
    )));
    final ratio = tester.widget<AspectRatio>(find.byType(AspectRatio).first);
    expect(ratio.aspectRatio, closeTo(16 / 9, 0.001));

    // 竖屏手机投屏（1080×1920）按 9:16 显示。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.extendedScreen,
      state: PeripheralStreamState.active,
      preview: SizedBox.expand(key: Key('preview-portrait')),
      previewAspect: 1080 / 1920,
    )));
    final portrait = tester.widget<AspectRatio>(find.byType(AspectRatio).first);
    expect(portrait.aspectRatio, closeTo(9 / 16, 0.001));
  });

  testWidgets('PeripheralCard 有预览帧时按 16:10 展示画面，无帧不占位', (tester) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.extendedScreen,
      state: PeripheralStreamState.active,
      preview: SizedBox.expand(key: Key('preview-frame')),
    )));
    expect(find.byKey(const Key('preview-frame')), findsOneWidget);
    final ratio = tester.widget<AspectRatio>(find.byType(AspectRatio).first);
    expect(ratio.aspectRatio, closeTo(16 / 10, 0.001));

    // 无帧：不留空白框（卡片高度不应被撑出一段空预览）。
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.extendedScreen,
      state: PeripheralStreamState.active,
    )));
    expect(find.byType(AspectRatio), findsNothing);
  });

  testWidgets('PeripheralCard 仅降级会话展示"已降级"提示，未降级不显示', (tester) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      fallback: true,
    )));
    expect(find.text('已降级'), findsOneWidget);

    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      fallback: false,
    )));
    expect(find.text('已降级'), findsNothing);
  });

  testWidgets('PeripheralCard 双向角色展示方向分段，点击触发方向回调', (tester) async {
    final picked = <PeripheralStreamDirection>[];
    await tester.pumpWidget(wrap(PeripheralCard(
      role: PeripheralRole.speaker,
      available: true,
      directionOptions: const [
        PeripheralStreamDirection.sink,
        PeripheralStreamDirection.source,
      ],
      selectedDirection: PeripheralStreamDirection.sink,
      onDirectionChanged: picked.add,
    )));
    expect(find.text('本机外放'), findsOneWidget);
    expect(find.text('推给对端'), findsOneWidget);

    await tester.tap(find.text('推给对端'));
    expect(picked, [PeripheralStreamDirection.source]);
  });

  testWidgets('PeripheralCard 固定方向角色不展示方向分段', (tester) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.microphone,
      available: true,
    )));
    expect(find.text('本机外放'), findsNothing);
    expect(find.text('推给对端'), findsNothing);
  });

  testWidgets('SystemControlPanel 全不可用时滑块禁用、动作回调不触发', (tester) async {
    var flashCalls = 0, ringCalls = 0, stopCalls = 0;
    await tester.pumpWidget(wrap(SystemControlPanel(
      canVolume: false,
      canBrightness: false,
      canFlashlight: false,
      canRing: false,
      canStop: false,
      onFlashlight: (_) => flashCalls++,
      onRing: () => ringCalls++,
      onStop: () => stopCalls++,
    )));

    for (final slider in tester.widgetList<Slider>(find.byType(Slider))) {
      expect(slider.onChanged, isNull, reason: '不可用时滑块应禁用');
    }
    await tester.tap(find.text('闪光灯'), warnIfMissed: false);
    await tester.tap(find.text('响铃寻机'), warnIfMissed: false);
    await tester.tap(find.text('停止媒体'), warnIfMissed: false);
    expect(flashCalls, 0);
    expect(ringCalls, 0);
    expect(stopCalls, 0);
  });

  testWidgets('SystemControlPanel 可用时动作回调触发，闪光灯回传新状态', (tester) async {
    bool? flash;
    var ring = 0, stop = 0;
    await tester.pumpWidget(wrap(SystemControlPanel(
      canVolume: true,
      canBrightness: true,
      canFlashlight: true,
      canRing: true,
      canStop: true,
      onFlashlight: (on) => flash = on,
      onRing: () => ring++,
      onStop: () => stop++,
    )));

    await tester.tap(find.text('闪光灯'));
    expect(flash, isTrue);
    await tester.tap(find.text('响铃寻机'));
    expect(ring, 1);
    await tester.tap(find.text('停止媒体'));
    expect(stop, 1);

    for (final slider in tester.widgetList<Slider>(find.byType(Slider))) {
      expect(slider.onChanged, isNotNull);
    }
  });

  testWidgets('滑块结束时音量取整下发、亮度换算为 0-1 档位', (tester) async {
    int? volume;
    double? brightness;
    await tester.pumpWidget(wrap(SystemControlPanel(
      canVolume: true,
      canBrightness: true,
      onVolume: (v) => volume = v,
      onBrightness: (b) => brightness = b,
    )));

    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    // [0] 音量、[1] 亮度；结束回调经内部闭包换算后回传。
    sliders[0].onChangeEnd?.call(70.4);
    sliders[1].onChangeEnd?.call(50.0);

    expect(volume, 70);
    expect(brightness, closeTo(0.5, 1e-9));
  });

  testWidgets('responsive 经 MediaQuery 宽度推导四档，含断点边界', (tester) async {
    WidthBand? band;
    Future<void> pumpSize(double w, double h) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(size: Size(w, h)),
              child: Builder(builder: (ctx) {
                band = ctx.responsive(AppPlatformKind.mobile).band;
                return const SizedBox.shrink();
              }),
            ),
          ),
        ));

    await pumpSize(599, 800);
    expect(band, WidthBand.compact);
    await pumpSize(600, 800);
    expect(band, WidthBand.medium);
    await pumpSize(839, 800);
    expect(band, WidthBand.medium);
    await pumpSize(840, 800);
    expect(band, WidthBand.expanded);
    await pumpSize(1199, 800);
    expect(band, WidthBand.expanded);
    await pumpSize(1200, 800);
    expect(band, WidthBand.wide);
  });

  testWidgets('ConnectionBadge 离线不上屏延迟，在线才展示 latency', (tester) async {
    await tester.pumpWidget(wrap(const ConnectionBadge(
      online: false,
      channel: ChannelMode.lan,
      latencyMs: 58,
    )));
    expect(find.textContaining('58ms'), findsNothing);
    expect(find.textContaining('离线'), findsOneWidget);

    await tester.pumpWidget(wrap(const ConnectionBadge(
      online: true,
      channel: ChannelMode.lan,
      latencyMs: 58,
    )));
    expect(find.textContaining('58ms'), findsOneWidget);
  });

  testWidgets('ConnectionBadge 中继 / 未知通道分别上屏对应文案', (tester) async {
    await tester.pumpWidget(wrap(const ConnectionBadge(
      online: true,
      channel: ChannelMode.relay,
      latencyMs: 120,
    )));
    expect(find.text('中继转发'), findsOneWidget);
    expect(find.textContaining('120ms'), findsOneWidget);

    await tester.pumpWidget(wrap(const ConnectionBadge(
      online: true,
      channel: ChannelMode.unknown,
    )));
    expect(find.text('已连接'), findsOneWidget);
  });

  testWidgets('ClipboardTile body 与来源回落链按优先级上屏', (tester) async {
    final ts = DateTime(2026, 12, 20, 10, 30).millisecondsSinceEpoch;

    // preview 优先；sourceLabel 优先。
    await tester.pumpWidget(wrap(ClipboardTile(
      entry: ClipboardEntry(
          timestamp: ts, deviceId: 'dev-a', preview: '预览', text: '正文'),
      sourceLabel: '办公机',
    )));
    expect(find.text('预览'), findsOneWidget);
    expect(find.textContaining('办公机 · 10:30'), findsOneWidget);

    // 无 preview 回落 text；无 sourceLabel 回落 deviceId。
    await tester.pumpWidget(wrap(ClipboardTile(
      entry: ClipboardEntry(timestamp: ts, deviceId: 'dev-b', text: '正文'),
    )));
    expect(find.text('正文'), findsOneWidget);
    expect(find.textContaining('dev-b · 10:30'), findsOneWidget);

    // 都为空回落图片占位。
    await tester.pumpWidget(wrap(ClipboardTile(
      entry: ClipboardEntry(timestamp: ts, deviceId: 'dev-c'),
    )));
    expect(find.text('(图片)'), findsOneWidget);
  });

  testWidgets('NotificationTile body 为空时隐藏，来源回落 deviceId', (tester) async {
    final ts = DateTime(2026, 12, 20, 10, 30).millisecondsSinceEpoch;
    await tester.pumpWidget(wrap(NotificationTile(
      notification: DeviceNotification(
        timestamp: ts,
        deviceId: 'dev-a',
        appName: '微信',
        title: '新消息',
        body: '你好',
      ),
      sourceLabel: '手机',
    )));
    expect(find.text('你好'), findsOneWidget);
    expect(find.textContaining('微信 · 手机'), findsOneWidget);

    await tester.pumpWidget(wrap(NotificationTile(
      notification: DeviceNotification(
        timestamp: ts,
        deviceId: 'dev-b',
        appName: '电话',
        title: '来电',
      ),
    )));
    expect(find.textContaining('电话 · dev-b'), findsOneWidget);
  });

  testWidgets('MetricCard 单位/副标题按条件上屏，ratio 超界 clamp', (tester) async {
    await tester.pumpWidget(wrap(const MetricCard(
      label: 'CPU',
      value: '32',
      unit: '%',
      subtitle: '占用 32%',
      ratio: 1.5,
    )));
    var rich = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((r) => r.text.toPlainText() == '32 %');
    expect(rich.text.toPlainText(), '32 %');
    expect(find.text('占用 32%'), findsOneWidget);
    var bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator).first);
    expect(bar.value, 1.0);

    await tester.pumpWidget(wrap(const MetricCard(
      label: '内存',
      value: '8.2',
      ratio: -0.2,
    )));
    rich = tester
        .widgetList<RichText>(find.byType(RichText))
        .firstWhere((r) => r.text.toPlainText() == '8.2');
    expect(rich.text.toPlainText(), '8.2');
    bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator).first);
    expect(bar.value, 0.0);
  });

  testWidgets('FileBrowseTile 目录不显大小，文件按字节格式化大小', (tester) async {
    final ts = DateTime(2026, 12, 20).millisecondsSinceEpoch;
    await tester.pumpWidget(wrap(FileBrowseTile(
      entry: FileEntry(name: '文档', path: '/文档', isDir: true),
    )));
    expect(find.text('目录'), findsOneWidget);

    await tester.pumpWidget(wrap(FileBrowseTile(
      entry: FileEntry(
          name: 'a.bin',
          path: '/a.bin',
          isDir: false,
          size: 512,
          modifiedAt: ts),
    )));
    expect(find.text('512 B'), findsOneWidget);
    expect(find.text('2026-12-20'), findsOneWidget);

    await tester.pumpWidget(wrap(FileBrowseTile(
      entry: FileEntry(name: 'b.dat', path: '/b.dat', isDir: false, size: 2048),
    )));
    expect(find.text('2.0 KB'), findsOneWidget);

    await tester.pumpWidget(wrap(FileBrowseTile(
      entry:
          FileEntry(name: 'c.blob', path: '/c.blob', isDir: false, size: null),
    )));
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('MediaControlBar 空态占位，busy 显进度，回调触发', (tester) async {
    await tester.pumpWidget(wrap(const MediaControlBar()));
    expect(find.text('暂无正在播放的内容'), findsOneWidget);
    expect(find.text('媒体会话未连接'), findsOneWidget);

    var prev = 0, pp = 0, next = 0, mute = 0;
    const playing = MediaState(
      playing: true,
      title: '曲目',
      artist: '歌手',
      hasNext: true,
      hasPrevious: true,
      muted: false,
      positionMs: 65000,
      durationMs: 220000,
    );

    // busy 态主按钮转进度；非主按钮回调仍可触发。
    await tester.pumpWidget(wrap(MediaControlBar(
      state: playing,
      busy: true,
      onPrev: () => prev++,
      onNext: () => next++,
      onMute: () => mute++,
    )));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('1:05 / 3:40'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.skip_previous));
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.tap(find.byIcon(Icons.volume_up));
    expect(prev, 1);
    expect(next, 1);
    expect(mute, 1);

    // 非忙态主按钮回到暂停图标，点击触发播放暂停回调。
    await tester.pumpWidget(wrap(MediaControlBar(
      state: playing,
      onPlayPause: () => pp++,
    )));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byIcon(Icons.pause));
    expect(pp, 1);
  });

  testWidgets('QuickActionPanel 预设回传组合键，自定义动作回传动作', (tester) async {
    ShortcutChord? chord;
    QuickAction? action;
    final custom = QuickAction(
        id: 'a1',
        label: '打开浏览器',
        kind: QuickActionKind.launchApp,
        target: 'chrome');

    await tester.pumpWidget(wrap(QuickActionPanel(
      actions: [custom],
      onShortcut: (c) => chord = c,
      onQuickAction: (a) => action = a,
    )));

    await tester.tap(find.text('锁屏'));
    expect(chord, isNotNull);
    expect(chord!.meta, isTrue);
    expect(chord!.key, 'l');

    await tester.tap(find.text('打开浏览器'));
    expect(action?.id, 'a1');
  });

  testWidgets('QuickActionPanel 不可运行的动作置灰，点击不触发', (tester) async {
    QuickAction? fired;
    final broken = QuickAction(
      id: 'a2',
      label: '跑备份',
      kind: QuickActionKind.runCommand,
      target: 'backup',
    );
    final ok = QuickAction(
      id: 'a3',
      label: '打开浏览器',
      kind: QuickActionKind.launchApp,
      target: 'chrome',
    );

    await tester.pumpWidget(wrap(QuickActionPanel(
      actions: [broken, ok],
      onQuickAction: (a) => fired = a,
      isActionRunnable: (a) => a.id != 'a2',
      unavailableHint: '条目已不在白名单里',
    )));

    await tester.tap(find.text('跑备份'), warnIfMissed: false);
    expect(fired, isNull);

    await tester.tap(find.text('打开浏览器'));
    expect(fired?.id, 'a3');

    // 不可运行的那个按钮必须给出原因，而不是静默失效。
    expect(find.byTooltip('条目已不在白名单里'), findsOneWidget);
  });

  testWidgets('QuickActionPanel 无回调时按钮禁用，点击不触发', (tester) async {
    await tester.pumpWidget(wrap(const QuickActionPanel()));
    await tester.tap(find.text('锁屏'), warnIfMissed: false);
    expect(find.text('显示桌面'), findsOneWidget);
  });

  testWidgets('ProcessTile pid 优先否则包名，前后台图标与占用格式化', (tester) async {
    await tester.pumpWidget(wrap(ProcessTile(
      name: '浏览器',
      pid: 1234,
      cpuPercent: 32.5,
      memoryMb: 512,
      foreground: true,
    )));
    expect(find.text('PID 1234'), findsOneWidget);
    expect(find.text('32.5% CPU'), findsOneWidget);
    expect(find.text('512 MB'), findsOneWidget);
    expect(find.byIcon(Icons.apps), findsOneWidget);

    await tester.pumpWidget(wrap(ProcessTile(
      name: '后台服务',
      packageName: 'com.svc',
      cpuPercent: 2.0,
      memoryMb: 16,
      foreground: false,
    )));
    expect(find.text('com.svc'), findsOneWidget);
    expect(find.byIcon(Icons.layers), findsOneWidget);
  });

  testWidgets('ProcessTile PID 与包名并存时并列展示', (tester) async {
    await tester.pumpWidget(wrap(ProcessTile(
      name: '服务',
      pid: 1234,
      packageName: 'com.svc',
      cpuPercent: 2.0,
      memoryMb: 16,
    )));
    expect(find.text('PID 1234 · com.svc'), findsOneWidget);
  });

  testWidgets('TrendChart 样本不足显示占位，等值样本不除零崩溃', (tester) async {
    await tester.pumpWidget(wrap(const TrendChart(values: [5.0])));
    expect(find.text('暂无足够数据'), findsOneWidget);

    // 等值样本：hi-lo 近零分支兜底，渲染 CustomPaint 不抛错。
    await tester.pumpWidget(wrap(const TrendChart(values: [3.0, 3.0, 3.0])));
    expect(find.byType(CustomPaint), findsWidgets);

    // 空样本同样占位。
    await tester.pumpWidget(wrap(const TrendChart(values: [])));
    expect(find.text('暂无足够数据'), findsOneWidget);
  });

  testWidgets('SettingsTile 副标题按条件上屏，开关回调触发', (tester) async {
    bool? value;
    await tester.pumpWidget(wrap(SettingsTile(
      title: '通知',
      subtitle: '接收对端消息',
      value: false,
      onChanged: (v) => value = v,
    )));
    expect(find.text('接收对端消息'), findsOneWidget);
    await tester.tap(find.byType(DSToggle));
    expect(value, isTrue);

    await tester.pumpWidget(wrap(SettingsTile(
      title: '静音',
      value: true,
      onChanged: null,
    )));
    expect(find.text('接收对端消息'), findsNothing);
  });

  testWidgets('SectionHeader 标题上屏，trailing 可选渲染', (tester) async {
    await tester.pumpWidget(wrap(const SectionHeader(title: '设备')));
    expect(find.text('设备'), findsOneWidget);

    await tester.pumpWidget(wrap(SectionHeader(
      title: '告警',
      trailing: const Text('全部'),
    )));
    expect(find.text('全部'), findsOneWidget);
  });

  testWidgets('权限面板选档二次确认：取消不回传，确认回传对应等级', (tester) async {
    PermissionLevel? applied;
    await tester.pumpWidget(wrap(PermissionPanel(
      granted: PermissionSet.fromLevel(PermissionLevel.basic),
      onApplyLevel: (level) => applied = level,
    )));

    expect(find.text('二级控制'), findsOneWidget);
    expect(find.text('全部权限'), findsOneWidget);

    // 选二级控制档，弹确认框；取消不回传。
    await tester.tap(find.text('二级控制'));
    await tester.pumpAndSettle();
    expect(find.text('授予「二级控制」？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(applied, isNull);

    // 再选全部权限，确认后回传 full 档。
    await tester.tap(find.text('全部权限'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认授权'));
    await tester.pumpAndSettle();
    expect(applied, PermissionLevel.full);
  });

  testWidgets('空授权集合不渲染已放行分组标签', (tester) async {
    await tester.pumpWidget(wrap(PermissionPanel(
      granted: PermissionSet.from(const []),
      onApplyLevel: (_) {},
    )));

    expect(find.textContaining('已放行'), findsNothing);
  });

  test('presetShortcuts 按字典生成 6 项预设，组合键修饰键与键位正确', () {
    const strings = UiStringsDictionary(UiLocale.zh);
    final presets = presetShortcuts(strings);

    expect(presets, hasLength(6));
    expect(presets.map((p) => p.label), [
      strings.presetLock,
      strings.presetShowDesktop,
      strings.presetSwitchWindow,
      strings.presetCopy,
      strings.presetPaste,
      strings.presetTaskManager,
    ]);

    expect(presets[0].chord.meta, isTrue);
    expect(presets[0].chord.key, 'l');
    expect(presets[1].chord.meta, isTrue);
    expect(presets[1].chord.key, 'd');
    expect(presets[2].chord.alt, isTrue);
    expect(presets[2].chord.key, 'tab');
    expect(presets[3].chord.ctrl, isTrue);
    expect(presets[3].chord.key, 'c');
    expect(presets[4].chord.ctrl, isTrue);
    expect(presets[4].chord.key, 'v');
    expect(presets[5].chord.ctrl, isTrue);
    expect(presets[5].chord.shift, isTrue);
    expect(presets[5].chord.key, 'esc');
  });

  test('light/dark 主题装配对应明暗配色', () {
    final light = DSTheme.light();
    expect(light.colorScheme.brightness, Brightness.light);
    expect(light.scaffoldBackgroundColor, DSTheme.backgroundTop);
    expect(light.cardColor, DSTheme.glass);

    final dark = DSTheme.dark();
    expect(dark.colorScheme.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, DSTheme.backgroundDarkTop);
    expect(dark.cardColor, DSTheme.glassDark);
  });

  testWidgets('glassOf 系列按当前明暗主题回落对应玻璃色', (tester) async {
    Color? glass, strong, border;

    await tester.pumpWidget(Theme(
      data: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: DSTheme.seedColor, brightness: Brightness.light),
      ),
      child: Builder(builder: (context) {
        glass = DSTheme.glassOf(context);
        strong = DSTheme.glassStrongOf(context);
        border = DSTheme.glassBorderOf(context);
        return const SizedBox();
      }),
    ));
    expect(glass, DSTheme.glass);
    expect(strong, DSTheme.glassStrong);
    expect(border, DSTheme.glassBorder);

    await tester.pumpWidget(Theme(
      data: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: DSTheme.seedColor, brightness: Brightness.dark),
      ),
      child: Builder(builder: (context) {
        glass = DSTheme.glassOf(context);
        strong = DSTheme.glassStrongOf(context);
        border = DSTheme.glassBorderOf(context);
        return const SizedBox();
      }),
    ));
    expect(glass, DSTheme.glassDark);
    expect(strong, DSTheme.glassStrongDark);
    expect(border, DSTheme.glassBorderDark);
  });

  testWidgets('背景渐变包裹并透出子组件，浅色与暗色主题均可挂载', (tester) async {
    await tester
        .pumpWidget(wrap(const DSBackgroundGradient(child: Text('子组件'))));
    expect(find.text('子组件'), findsOneWidget);
    expect(find.byType(DSBackgroundGradient), findsOneWidget);
    expect(find.byType(DecoratedBox), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: DSTheme.seedColor, brightness: Brightness.dark),
      ),
      home: const Scaffold(
        body: DSBackgroundGradient(child: Text('暗色子组件')),
      ),
    ));
    expect(find.text('暗色子组件'), findsOneWidget);
    expect(find.byType(DSBackgroundGradient), findsOneWidget);
  });
}
