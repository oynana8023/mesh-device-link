import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

CommandDispatcher _dispatcher(PermissionSet permissions) {
  return CommandDispatcher(
    permissions: permissions,
    localDeviceId: 'local',
    peerDeviceId: 'peer',
    executor: (command, args) async => CommandReceipt.ok(),
  );
}

void main() {
  test('合法指针点击通过校验并执行', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.pointerTap,
      {'button': 'left'},
      'r1',
    );
    expect(receipt.success, true);
  });

  test('非法按键被参数校验拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.pointerTap,
      {'button': 'side'},
      'r2',
    );
    expect(receipt.success, false);
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('空文本输入被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.keyText,
      {'text': ''},
      'r3',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('拖拽阶段非法被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.pointerDrag,
      {'button': 'left', 'phase': 'jump', 'dx': 0, 'dy': 0},
      'r4',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('未授予输入权限时拒绝执行', () async {
    final repo = _dispatcher(PermissionSet.defaults());
    final receipt = await repo.dispatch(
      DeviceCommand.pointerMove,
      {'dx': 1, 'dy': 1},
      'r5',
    );
    expect(receipt.success, false);
    expect(receipt.errorCode, CommandError.denied);
  });

  test('权限不足时不调用执行器（零调用守护）', () async {
    var calls = 0;
    final repo = CommandDispatcher(
      permissions: PermissionSet.defaults(),
      localDeviceId: 'local',
      peerDeviceId: 'peer',
      executor: (command, args) async {
        calls++;
        return CommandReceipt.ok();
      },
    );
    final receipt = await repo.dispatch(
      DeviceCommand.pointerMove,
      {'dx': 1, 'dy': 1},
      'r6',
    );
    expect(receipt.errorCode, CommandError.denied);
    expect(calls, 0);
  });

  test('音量越界被参数校验拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlVolume),
    );
    final low = await repo.dispatch(
      DeviceCommand.volumeSet,
      {'volume': -1},
      'r7',
    );
    final high = await repo.dispatch(
      DeviceCommand.volumeSet,
      {'volume': 101},
      'r8',
    );
    expect(low.errorCode, CommandError.invalidArg);
    expect(high.errorCode, CommandError.invalidArg);
  });

  test('饱和度越界被参数校验拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlDisplay),
    );
    const args = {'saturation': 101};
    final receipt = await repo.dispatch(
      DeviceCommand.displaySaturationSet,
      args,
      'r15',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('剪贴板空内容被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.clipboardSync),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.clipboardPush,
      {'text': ''},
      'r16',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('闪光灯开关参数非布尔被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlPhoneFlash),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.flashlightToggle,
      {'on': 'yes'},
      'r17',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('定时动作缺正延时或缺动作被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final noDelay = await repo.dispatch(
      DeviceCommand.scheduleAction,
      {'action': 'sleep'},
      'r9',
    );
    final badDelay = await repo.dispatch(
      DeviceCommand.scheduleAction,
      {'delayMs': 0, 'action': 'sleep'},
      'r10',
    );
    final noAction = await repo.dispatch(
      DeviceCommand.scheduleAction,
      {'delayMs': 1000},
      'r11',
    );
    expect(noDelay.errorCode, CommandError.invalidArg);
    expect(badDelay.errorCode, CommandError.invalidArg);
    expect(noAction.errorCode, CommandError.invalidArg);
  });

  test('快捷动作缺动作标识与目标被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.runQuickAction,
      {},
      'r12',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('执行器抛异常兜底为 failed，不向调用方穿透', () async {
    final audits = <AuditEntry>[];
    final repo = CommandDispatcher(
      permissions: PermissionSet.defaults().grant(Permission.controlVolume),
      localDeviceId: 'local',
      peerDeviceId: 'peer',
      executor: (command, args) async => throw StateError('boom'),
      onAudit: audits.add,
    );
    final receipt = await repo.dispatch(
      DeviceCommand.volumeSet,
      {'volume': 50},
      'r13',
    );
    expect(receipt.success, false);
    expect(receipt.errorCode, CommandError.failed);
    expect(audits.any((e) => e.result == AuditResult.failed), true);
  });

  test('denied 回执记 denied 审计，普通失败记 failed', () async {
    final audits = <AuditEntry>[];
    final repo = CommandDispatcher(
      permissions: PermissionSet.defaults().grant(Permission.controlVolume),
      localDeviceId: 'local',
      peerDeviceId: 'peer',
      executor: (command, args) async =>
          CommandReceipt.failed(CommandError.denied, 'no grant'),
      onAudit: audits.add,
    );
    await repo.dispatch(DeviceCommand.volumeSet, {'volume': 1}, 'r14');
    expect(audits.last.result, AuditResult.denied);
  });
}
