import 'package:flutter_test/flutter_test.dart';
import 'package:ds_sensor/ds_sensor.dart';

void main() {
  group('SensorKey 注册表', () {
    test('byKey 命中已知键并带回单位与分类', () {
      final key = SensorKey.byKey('cpu.usage');
      expect(key, isNotNull);
      expect(key!.label, 'CPU 占用');
      expect(key.unit, '%');
      expect(key.category, SensorCategory.cpu);
    });

    test('电流键与电压 / 功耗同属 system 分类，单位为 A', () {
      final current = SensorKey.byKey('system.current');
      expect(current, isNotNull);
      expect(current!.unit, 'A');
      expect(current.category, SensorCategory.system);
      expect(
          SensorKey.byKey('system.voltage')!.category, SensorCategory.system);
    });

    test('CPU/GPU 功耗与内存温度键单位与分类登记正确', () {
      expect(SensorKey.byKey('cpu.power')!.unit, 'W');
      expect(SensorKey.byKey('cpu.power')!.category, SensorCategory.cpu);
      expect(SensorKey.byKey('gpu.power')!.unit, 'W');
      expect(SensorKey.byKey('gpu.power')!.category, SensorCategory.gpu);
      expect(SensorKey.byKey('memory.temperature')!.unit, '°C');
      expect(SensorKey.byKey('memory.temperature')!.category,
          SensorCategory.memory);
    });

    test('byKey 未登记键返回 null', () {
      expect(SensorKey.byKey('not.registered'), isNull);
      expect(SensorKey.byKey(''), isNull);
    });

    test('all 注册表键唯一不重复，标签非空', () {
      final keys = SensorKey.all.map((k) => k.key).toList();
      expect(keys.toSet().length, keys.length, reason: '存在重复指标键');
      for (final k in SensorKey.all) {
        expect(k.label.trim(), isNotEmpty, reason: '${k.key} 标签为空');
      }
    });

    test('all 中每个键都能被 byKey 找回（双向一致）', () {
      for (final k in SensorKey.all) {
        expect(SensorKey.byKey(k.key)?.key, k.key, reason: '${k.key} 未注册');
      }
    });
  });
}
