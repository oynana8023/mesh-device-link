import 'package:flutter_test/flutter_test.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  group('看板展示数据模型字段透出', () {
    test('MetricData 持有标签/取值/单位/进度/副标题', () {
      const m = MetricData(
        label: 'CPU',
        value: '42',
        unit: '%',
        ratio: 0.42,
        subtitle: '核心 8',
      );
      expect(m.label, 'CPU');
      expect(m.value, '42');
      expect(m.unit, '%');
      expect(m.ratio, closeTo(0.42, 1e-9));
      expect(m.subtitle, '核心 8');
    });

    test('ProcessData 默认前台标志与占用归零，可覆盖', () {
      const p = ProcessData(
        name: '系统',
        pid: 1234,
        cpuPercent: 8.5,
        memoryMb: 64,
        foreground: true,
        packageName: 'com.os.system',
      );
      expect(p.name, '系统');
      expect(p.pid, 1234);
      expect(p.cpuPercent, 8.5);
      expect(p.memoryMb, 64);
      expect(p.foreground, isTrue);
      expect(p.packageName, 'com.os.system');

      const def = ProcessData(name: '空闲');
      expect(def.cpuPercent, 0);
      expect(def.memoryMb, 0);
      expect(def.foreground, isFalse);
    });

    test('BluetoothData 类型与电量可选，连接态可声明', () {
      const b = BluetoothData(
        name: '耳机',
        kind: 'audio',
        connected: true,
        batteryPercent: 80,
        address: 'A8:11:22:33:44:55',
      );
      expect(b.name, '耳机');
      expect(b.kind, 'audio');
      expect(b.connected, isTrue);
      expect(b.batteryPercent, 80);
      expect(b.address, 'A8:11:22:33:44:55');

      const off = BluetoothData(name: '鼠标');
      expect(off.connected, isFalse);
      expect(off.kind, isNull);
      expect(off.batteryPercent, isNull);
      expect(off.address, isNull);
    });
  });

  group('presetShortcuts 预设组合键集合', () {
    test('中文字典返回六组预设，标签非空且组合键符合预期', () {
      final presets = presetShortcuts(const UiStringsDictionary(UiLocale.zh));
      expect(presets, hasLength(6));

      final chords = presets.map((p) => p.chord).toList();
      expect(chords[0].meta, isTrue);
      expect(chords[0].key, 'l');
      expect(chords[1].meta, isTrue);
      expect(chords[1].key, 'd');
      expect(chords[2].alt, isTrue);
      expect(chords[2].key, 'tab');
      expect(chords[3].ctrl, isTrue);
      expect(chords[3].key, 'c');
      expect(chords[4].ctrl, isTrue);
      expect(chords[4].key, 'v');
      expect(chords[5].ctrl, isTrue);
      expect(chords[5].shift, isTrue);
      expect(chords[5].key, 'esc');

      for (final p in presets) {
        expect(p.label, isNotEmpty);
        expect(p.icon, isNotNull);
      }
    });

    test('英文字典同样返回六组，标签取英文文案', () {
      final presets = presetShortcuts(const UiStringsDictionary(UiLocale.en));
      expect(presets, hasLength(6));
      for (final p in presets) {
        expect(p.label, isNotEmpty);
      }
    });
  });
}
