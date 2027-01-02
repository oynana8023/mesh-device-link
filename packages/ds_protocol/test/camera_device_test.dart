import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseList 接受包装对象与裸列表，丢弃无 id 条目', () {
    final wrapped = CameraDeviceInfo.parseList({
      'devices': [
        {'id': 'a', 'label': 'A'},
        {'id': '', 'label': 'no id'},
        42,
      ],
    });
    expect(wrapped.map((e) => e.id), ['a']);

    final bare = CameraDeviceInfo.parseList([
      {'id': 'b', 'label': 'B', 'facing': 'front'},
    ]);
    expect(bare.single.facing, 'front');

    expect(CameraDeviceInfo.parseList(null), isEmpty);
    expect(CameraDeviceInfo.parseList(const <String, dynamic>{}), isEmpty);
  });

  test('displayName 组合朝向与使用中标记', () {
    expect(const CameraDeviceInfo(id: 'x', label: 'USB').displayName, 'USB');
    expect(
      const CameraDeviceInfo(id: 'y', label: 'C', facing: 'back', active: true)
          .displayName,
      'C · 后置 / 使用中',
    );
    expect(
      const CameraDeviceInfo(id: 'z', label: 'D', facing: 'external')
          .displayName,
      'D · 外接',
    );
  });

  test('copyWith 只改指定字段', () {
    const base = CameraDeviceInfo(id: 'i', label: 'L', facing: 'back');
    final updated = base.copyWith(label: 'M', active: true);
    expect(updated.id, 'i');
    expect(updated.label, 'M');
    expect(updated.facing, 'back');
    expect(updated.active, isTrue);
  });

  test('AppSettings 新增 cameraDevice：默认空串、往返保留、旧数据回落', () {
    expect(const AppSettings().cameraDevice, isEmpty);
    expect(AppSettings.fromJson(const {'closeToTray': false}).cameraDevice, '');
    final round = AppSettings.fromJson(
      const AppSettings().copyWith(cameraDevice: 'USB Camera').toJson(),
    );
    expect(round.cameraDevice, 'USB Camera');
    expect(
      const AppSettings().copyWith(cameraDevice: 'x').copyWith().cameraDevice,
      'x',
    );
  });
}
