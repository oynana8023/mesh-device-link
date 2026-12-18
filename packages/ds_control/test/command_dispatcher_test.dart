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

  test('NaN / Infinity 数值被拒绝，不绕过范围校验', () async {
    final repo = _dispatcher(
      PermissionSet.defaults()
          .grant(Permission.controlVolume)
          .grant(Permission.controlInput),
    );
    final nanVolume = await repo.dispatch(
        DeviceCommand.volumeSet, {'volume': double.nan}, 'r7a');
    final infVolume = await repo.dispatch(
        DeviceCommand.volumeSet, {'volume': double.infinity}, 'r7b');
    final nanMove = await repo.dispatch(
        DeviceCommand.pointerMove, {'dx': double.nan, 'dy': 1}, 'r7c');
    final infScroll = await repo.dispatch(DeviceCommand.pointerScroll,
        {'dx': 1, 'dy': double.negativeInfinity}, 'r7d');
    expect(
      [nanVolume, infVolume, nanMove, infScroll]
          .every((r) => r.errorCode == CommandError.invalidArg),
      true,
    );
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

  test('定时延时超过 24 小时被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final tooLong = await repo.dispatch(
      DeviceCommand.scheduleAction,
      {'delayMs': 86400001, 'action': 'sleep'},
      'r11b',
    );
    expect(tooLong.errorCode, CommandError.invalidArg);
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

  test('快捷动作标识为纯空格被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.runQuickAction,
      {'actionId': '   '},
      'r12b',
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

  test('亮熄屏 on 非布尔被拒绝，布尔值通过', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlDisplay),
    );
    final bad = await repo.dispatch(
      DeviceCommand.displayPower,
      {'on': 1},
      'r18',
    );
    final ok = await repo.dispatch(
      DeviceCommand.displayPower,
      {'on': true},
      'r19',
    );
    expect(bad.errorCode, CommandError.invalidArg);
    expect(ok.success, true);
  });

  test('进程启动缺包名 / 应用名被拒绝，带包名通过', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlProcess),
    );
    final bad = await repo.dispatch(DeviceCommand.processLaunch, {}, 'r20');
    final ok = await repo.dispatch(
      DeviceCommand.processLaunch,
      {'package': 'com.example.app'},
      'r21',
    );
    expect(bad.errorCode, CommandError.invalidArg);
    expect(ok.success, true);
  });

  test('结束进程缺有效目标被拒绝，带 pid 通过', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlProcess),
    );
    final bad = await repo.dispatch(
      DeviceCommand.processTerminate,
      {},
      'r22',
    );
    final badPid = await repo.dispatch(
      DeviceCommand.processTerminate,
      {'pid': 0},
      'r23',
    );
    final ok = await repo.dispatch(
      DeviceCommand.processTerminate,
      {'pid': 1234},
      'r24',
    );
    expect(bad.errorCode, CommandError.invalidArg);
    expect(badPid.errorCode, CommandError.invalidArg);
    expect(ok.success, true);
  });

  test('进程号超上限被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlProcess),
    );
    final bad = await repo.dispatch(
      DeviceCommand.processTerminate,
      {'pid': 99999999},
      'r23b',
    );
    expect(bad.errorCode, CommandError.invalidArg);
  });

  test('外设类型非法被拒绝，合法外设通过', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlPeripheral),
    );
    final bad = await repo.dispatch(
      DeviceCommand.peripheralStart,
      {'peripheral': 'radio2'},
      'r25',
    );
    final ok = await repo.dispatch(
      DeviceCommand.peripheralStart,
      {'peripheral': 'microphone'},
      'r26',
    );
    expect(bad.errorCode, CommandError.invalidArg);
    expect(ok.success, true);
  });

  test('外设方向与规范字段非法被拒绝，合法通过', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlPeripheral),
    );
    final badDir = await repo.dispatch(
      DeviceCommand.peripheralStart,
      {'peripheral': 'microphone', 'direction': 'broadcast'},
      'r31',
    );
    final badSpec = await repo.dispatch(
      DeviceCommand.peripheralStart,
      {'peripheral': 'camera', 'spec': 'not-a-map'},
      'r32',
    );
    final ok = await repo.dispatch(
      DeviceCommand.peripheralStart,
      {
        'peripheral': 'extendedScreen',
        'direction': 'sink',
        'videoSpec': {'width': 1920, 'height': 1080, 'fps': 60},
      },
      'r33',
    );
    expect(badDir.errorCode, CommandError.invalidArg);
    expect(badSpec.errorCode, CommandError.invalidArg);
    expect(ok.success, true);
  });

  test('快捷键修饰键非字符串列表被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final bad = await repo.dispatch(
      DeviceCommand.sendShortcut,
      {'key': 'tab', 'modifiers': 123},
      'r27',
    );
    final ok = await repo.dispatch(
      DeviceCommand.sendShortcut,
      {
        'key': 'tab',
        'modifiers': ['ctrl']
      },
      'r28',
    );
    expect(bad.errorCode, CommandError.invalidArg);
    expect(ok.success, true);
  });

  test('快捷键按键名为纯空格被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.sendShortcut,
      {'key': '   '},
      'r27b',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('双击标记非布尔被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.pointerTap,
      {'button': 'left', 'doubleTap': 'yes'},
      'r29',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('亮度越界被参数校验拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlDisplay),
    );
    final low = await repo.dispatch(
        DeviceCommand.displayBrightnessSet, {'brightness': -1}, 'r30');
    final high = await repo.dispatch(
        DeviceCommand.displayBrightnessSet, {'brightness': 101}, 'r30b');
    expect(low.errorCode, CommandError.invalidArg);
    expect(high.errorCode, CommandError.invalidArg);
  });

  test('切换显示器缺少显示器标识被拒绝', () async {
    final repo = _dispatcher(PermissionSet.from(Permission.values));
    final empty = await repo.dispatch(DeviceCommand.displaySwitch, {}, 'r34');
    final blank = await repo.dispatch(
        DeviceCommand.displaySwitch, {'displayId': '  '}, 'r35');
    expect(empty.errorCode, CommandError.invalidArg);
    expect(blank.errorCode, CommandError.invalidArg);
  });

  test('拖拽非法按键被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt = await repo.dispatch(
      DeviceCommand.pointerDrag,
      {'button': 'side', 'phase': 'start', 'dx': 0, 'dy': 0},
      'r36',
    );
    expect(receipt.errorCode, CommandError.invalidArg);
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

  test('亮度缺值 / 越界被拒绝，合法亮度通过', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlDisplay),
    );
    final missing =
        await repo.dispatch(DeviceCommand.displayBrightnessSet, {}, 'b1');
    final low = await repo.dispatch(
        DeviceCommand.displayBrightnessSet, {'brightness': -5}, 'b2');
    final high = await repo.dispatch(
        DeviceCommand.displayBrightnessSet, {'brightness': 120}, 'b3');
    expect(
      [missing, low, high].every((r) => r.errorCode == CommandError.invalidArg),
      true,
    );
    final ok = await repo.dispatch(
        DeviceCommand.displayBrightnessSet, {'brightness': 60}, 'b4');
    expect(ok.success, true);
  });

  test('切换显示器缺标识被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlDisplaySwitch),
    );
    final receipt = await repo.dispatch(DeviceCommand.displaySwitch, {}, 'b5');
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('指针移动 / 滚轮缺位移被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final move =
        await repo.dispatch(DeviceCommand.pointerMove, {'dx': 1}, 'b6');
    final scroll =
        await repo.dispatch(DeviceCommand.pointerScroll, {'dy': -2}, 'b7');
    expect(move.errorCode, CommandError.invalidArg);
    expect(scroll.errorCode, CommandError.invalidArg);
  });

  test('指针对角位移超上限被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final big = await repo.dispatch(
      DeviceCommand.pointerMove,
      {'dx': 100001, 'dy': 1},
      'b6b',
    );
    final negBig = await repo.dispatch(
      DeviceCommand.pointerScroll,
      {'dx': 1, 'dy': -200000},
      'b6c',
    );
    expect(big.errorCode, CommandError.invalidArg);
    expect(negBig.errorCode, CommandError.invalidArg);
  });

  test('指针拖拽合法通过，按键 / 位移非法被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final ok = await repo.dispatch(
      DeviceCommand.pointerDrag,
      {'button': 'left', 'phase': 'start', 'dx': 0, 'dy': 0},
      'b8',
    );
    expect(ok.success, true);
    final badButton = await repo.dispatch(
      DeviceCommand.pointerDrag,
      {'button': 'side', 'phase': 'start', 'dx': 0, 'dy': 0},
      'b9',
    );
    final badDelta = await repo.dispatch(
      DeviceCommand.pointerDrag,
      {'button': 'left', 'phase': 'start'},
      'b10',
    );
    expect(badButton.errorCode, CommandError.invalidArg);
    expect(badDelta.errorCode, CommandError.invalidArg);
  });

  test('输入文本非字符串被拒绝', () async {
    final repo = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final receipt =
        await repo.dispatch(DeviceCommand.keyText, {'text': 123}, 'b11');
    expect(receipt.errorCode, CommandError.invalidArg);
  });

  test('外设停止非法类型被拒绝，剪贴板 content 兜底通过', () async {
    final stop = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlPeripheral),
    );
    final bad = await stop.dispatch(
        DeviceCommand.peripheralStop, {'peripheral': 'camera2'}, 'b12');
    expect(bad.errorCode, CommandError.invalidArg);

    final clip = _dispatcher(
      PermissionSet.defaults().grant(Permission.clipboardSync),
    );
    final ok = await clip.dispatch(
        DeviceCommand.clipboardPush, {'content': '来自 content 字段'}, 'b13');
    expect(ok.success, true);
  });

  test('结束进程带应用名通过，快捷键缺组合定义被拒绝', () async {
    final proc = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlProcess),
    );
    final ok = await proc.dispatch(
        DeviceCommand.processTerminate, {'name': '浏览器'}, 'b14');
    expect(ok.success, true);

    final shortcut = _dispatcher(
      PermissionSet.defaults().grant(Permission.controlInput),
    );
    final bad = await shortcut.dispatch(DeviceCommand.sendShortcut, {}, 'b15');
    expect(bad.errorCode, CommandError.invalidArg);
  });

  test('回执错误码映射到对应 UI 文案，成功不提示', () {
    expect(receiptMessage(CommandReceipt.ok()), isNull);
    expect(receiptMessage(CommandReceipt.failed(CommandError.timeout)),
        contains('超时'));
    expect(receiptMessage(CommandReceipt.failed(CommandError.denied)),
        contains('权限不足'));
    expect(receiptMessage(CommandReceipt.failed(CommandError.unsupported)),
        contains('不支持'));
    expect(receiptMessage(CommandReceipt.failed(CommandError.invalidArg, 'x')),
        contains('参数无效'));
    expect(receiptMessage(CommandReceipt.failed(CommandError.failed, 'x')),
        contains('操作失败'));
  });

  test('无参命令空参数放行执行', () async {
    final repo = _dispatcher(PermissionSet.from(Permission.values));
    for (final command in noParamCommands) {
      final receipt = await repo.dispatch(command, {}, 'np-${command.name}');
      expect(receipt.success, true, reason: '无参命令 ${command.name} 应放行');
    }
  });

  test('命令分类完整：每个命令要么有显式参数规则，要么属于无参集合', () async {
    final repo = _dispatcher(PermissionSet.from(Permission.values));
    for (final command in DeviceCommand.values) {
      if (noParamCommands.contains(command)) continue;
      // 有参命令：缺少关键参数时应被参数校验拒绝，而非静默放行。
      final receipt = await repo.dispatch(command, {}, 'cls-${command.name}');
      expect(receipt.errorCode, CommandError.invalidArg,
          reason: '有参命令 ${command.name} 应定义显式参数校验');
    }
  });
}
