import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  test('权限位标签：每个枚举非空且两两不重复', () {
    final labels = Permission.values.map(permissionLabel).toList();
    for (final label in labels) {
      expect(label.trim(), isNotEmpty, reason: '权限标签不应为空');
    }
    expect(labels.toSet().length, labels.length, reason: '权限标签不应重复');
  });

  test('外设角色标签：每个枚举非空且两两不重复', () {
    final labels = PeripheralRole.values.map(peripheralRoleLabel).toList();
    for (final label in labels) {
      expect(label.trim(), isNotEmpty, reason: '外设角色标签不应为空');
    }
    expect(labels.toSet().length, labels.length, reason: '外设角色标签不应重复');
  });

  test('通用文案常量非空', () {
    expect(AppStrings.cancel, isNotEmpty);
    expect(AppStrings.confirmAuthorize, isNotEmpty);
    expect(AppStrings.accept, isNotEmpty);
    expect(AppStrings.decline, isNotEmpty);
    expect(AppStrings.insufficientData, isNotEmpty);
  });

  test('模板文案按参数拼接正确', () {
    expect(AppStrings.confirmTitle('基础访问'), '授予「基础访问」？');
    expect(AppStrings.jitterLabel('12'), '抖动 12 ms');
    expect(AppStrings.packetLossLabel('3.4'), '丢包 3.4%');
    expect(AppStrings.brightnessLabel('80'), '80% 亮度');
  });

  test('告警级别 / 审计结果标签：每个枚举非空且不重复', () {
    final alerts = AlertLevel.values.map(alertLevelLabel).toList();
    expect(alerts.every((l) => l.trim().isNotEmpty), isTrue);
    expect(alerts.toSet().length, alerts.length);

    final results = AuditResult.values.map(auditResultLabel).toList();
    expect(results.every((l) => l.trim().isNotEmpty), isTrue);
    expect(results.toSet().length, results.length);
  });

  test('链路徽标：离线优先，在线按通道给出标签', () {
    expect(channelBadgeLabel(ChannelMode.lan, online: false),
        AppStrings.badgeOffline);
    expect(channelBadgeLabel(ChannelMode.lan, online: true),
        AppStrings.badgeLanDirect);
    expect(channelBadgeLabel(ChannelMode.relay, online: true),
        AppStrings.badgeRelayForward);
    expect(channelBadgeLabel(ChannelMode.unknown, online: true),
        AppStrings.badgeConnected);
  });

  test('审计动作：已知动作映射中文，未知动作原样返回', () {
    expect(auditActionLabel('volumeSet'), '音量调节');
    expect(auditActionLabel('pointerDrag'), '指针拖拽');
    expect(auditActionLabel('unknownAction'), 'unknownAction');
  });

  test('媒体 / 文件 / 剪贴板空态常量非空', () {
    expect(AppStrings.mediaTitleEmpty, isNotEmpty);
    expect(AppStrings.mediaArtistEmpty, isNotEmpty);
    expect(AppStrings.dirLabel, isNotEmpty);
    expect(AppStrings.clipboardImage, isNotEmpty);
    expect(AppStrings.kindOther, isNotEmpty);
  });

  test('编码标签：视频 / 音频各档都有非空且互不相同的文案', () {
    final videos = VideoEncoding.values.map(videoEncodingLabel).toList();
    expect(videos.every((l) => l.trim().isNotEmpty), isTrue);
    expect(videos.toSet().length, videos.length);

    final audios = AudioEncoding.values.map(audioEncodingLabel).toList();
    expect(audios.every((l) => l.trim().isNotEmpty), isTrue);
    expect(audios.toSet().length, audios.length);
    // 技术名词要写准，别被翻译成「先进视频编码」这种看不懂的东西。
    expect(videoEncodingLabel(VideoEncoding.h264), 'H.264');
    expect(audioEncodingLabel(AudioEncoding.imaAdpcm), 'IMA-ADPCM 4:1');
  });
}
