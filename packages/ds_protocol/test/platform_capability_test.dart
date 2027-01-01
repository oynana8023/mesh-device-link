import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  group('平台落地目录一致性', () {
    test('目录校验无错误：命令有权限映射、高危未混入', () {
      expect(validatePlatformCatalog(), isEmpty);
    });

    test('落地目录不含高危 / 不可逆命令', () {
      for (final command in {
        ...mobileImplementedCommands,
        ...desktopImplementedCommands
      }) {
        expect(dangerousCommands.contains(command), isFalse,
            reason: '$command 属高危命令，未审批不得落地');
      }
    });

    test('mobile 目录与 Android 侧车已落地的命令一致（含外设串流起停）', () {
      expect(
        mobileImplementedCommands,
        equals({
          DeviceCommand.volumeSet,
          DeviceCommand.displayBrightnessSet,
          DeviceCommand.flashlightToggle,
          DeviceCommand.ringPhone,
          DeviceCommand.mediaNext,
          DeviceCommand.mediaPrevious,
          DeviceCommand.mediaPlayPause,
          DeviceCommand.mediaStop,
          DeviceCommand.mediaMuteToggle,
          DeviceCommand.peripheralStart,
          DeviceCommand.peripheralStop,
          // 无障碍手势注入：tap / swipe 由 dispatchGesture 落地，
          // 服务未开启时命令回 denied，仍算「已落地」。
          DeviceCommand.pointerMove,
          DeviceCommand.pointerTap,
          DeviceCommand.pointerDrag,
          DeviceCommand.pointerScroll,
          DeviceCommand.videoQualitySet,
          DeviceCommand.audioOutputList,
          DeviceCommand.audioOutputSet,
          // 快捷动作：启动应用 / 打开网址由原生落地，组合键与命令回 unsupported。
          DeviceCommand.runQuickAction,
        }),
      );
    });

    test('desktop 目录含已落地媒体键、音量、亮度、指针四件与组合快捷键', () {
      expect(
        desktopImplementedCommands,
        equals({
          DeviceCommand.mediaPlayPause,
          DeviceCommand.mediaNext,
          DeviceCommand.mediaPrevious,
          DeviceCommand.mediaStop,
          DeviceCommand.mediaMuteToggle,
          DeviceCommand.volumeSet,
          DeviceCommand.displayBrightnessSet,
          DeviceCommand.displayPower,
          DeviceCommand.pointerMove,
          DeviceCommand.pointerTap,
          DeviceCommand.pointerScroll,
          DeviceCommand.pointerDrag,
          DeviceCommand.sendShortcut,
          DeviceCommand.keyText,
          DeviceCommand.peripheralStart,
          DeviceCommand.peripheralStop,
          DeviceCommand.videoQualitySet,
          DeviceCommand.audioOutputList,
          DeviceCommand.audioOutputSet,
          DeviceCommand.runQuickAction,
        }),
      );
    });

    test('兜底编码为 PCM16 + MJPEG/裸 YUV，重压缩编码待编码器落地后补', () {
      // ADPCM 也进基线：Dart 侧纯算术，双端同构，不需要平台编码器。
      expect(baselineAudioEncodings,
          {AudioEncoding.pcm16, AudioEncoding.imaAdpcm});
      // MJPEG 进基线：无硬件编解码器也能出画面；H.264/H.265 仍未接入。
      expect(
          baselineVideoEncodings, {VideoEncoding.mjpeg, VideoEncoding.rawYuv});
      expect(baselineVideoEncodings.contains(VideoEncoding.h264), isFalse);
      expect(baselineVideoEncodings.contains(VideoEncoding.h265), isFalse);
    });

    test('高危集合只引用合法命令枚举', () {
      for (final command in dangerousCommands) {
        expect(DeviceCommand.values.contains(command), isTrue);
      }
    });

    test('高危命令权限位仅归 full 档，不在基础 / 二级档放行', () {
      for (final command in dangerousCommands) {
        final permission = commandPermission[command];
        expect(permission, isNotNull, reason: '高危命令 ${command.name} 缺少权限映射');
        expect(
          levelOfPermission(permission!),
          PermissionLevel.full,
          reason: '高危命令 ${command.name} 的权限位 $permission 归入 '
              '${levelOfPermission(permission)}，应仅 full 档放行',
        );
      }
    });
  });
}
