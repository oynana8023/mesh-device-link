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
}
