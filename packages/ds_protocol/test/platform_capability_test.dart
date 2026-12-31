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
          DeviceCommand.pointerMove,
          DeviceCommand.pointerTap,
          DeviceCommand.pointerScroll,
          DeviceCommand.pointerDrag,
          DeviceCommand.sendShortcut,
          DeviceCommand.keyText,
          DeviceCommand.peripheralStart,
          DeviceCommand.peripheralStop,
        }),
      );
    });

    test('兜底编码仅裸帧直传档，压缩编码待编码器落地后补', () {
      expect(baselineAudioEncodings, {AudioEncoding.pcm16});
      expect(baselineVideoEncodings, {VideoEncoding.rawYuv});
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
