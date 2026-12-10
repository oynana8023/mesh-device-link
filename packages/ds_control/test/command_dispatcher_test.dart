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
}
