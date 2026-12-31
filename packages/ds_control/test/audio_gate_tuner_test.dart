import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

void main() {
  test('缺口频繁超时 → 等待加档，直到上限封顶', () {
    final tuner = AudioGateTuner(window: 4, stepMs: 60);
    expect(tuner.waitMs, 240);
    var changed = false;
    for (var i = 0; i < 4; i++) {
      changed = tuner.onEvent(gaveUp: true) || changed;
    }
    expect(changed, isTrue);
    expect(tuner.waitMs, 300);

    // 一直差也不会无限涨。
    for (var round = 0; round < 20; round++) {
      for (var i = 0; i < 4; i++) {
        tuner.onEvent(gaveUp: true);
      }
    }
    expect(tuner.waitMs, 600);
  });

  test('连续干净窗口才降档，且不会低于下限', () {
    final tuner = AudioGateTuner(window: 2, cleanWindowsToLower: 2, stepMs: 60);
    tuner.reset(180);
    // 第一个干净窗口只累计连击，不降档。
    expect(tuner.onEvent(gaveUp: false), isFalse);
    expect(tuner.onEvent(gaveUp: false), isFalse);
    expect(tuner.waitMs, 180);
    // 第二个干净窗口达到 cleanWindowsToLower 才降一档。
    tuner.onEvent(gaveUp: false);
    expect(tuner.onEvent(gaveUp: false), isTrue);
    expect(tuner.waitMs, 120);
    // 降到下限后停住。
    for (var round = 0; round < 10; round++) {
      tuner.onEvent(gaveUp: false);
      tuner.onEvent(gaveUp: false);
    }
    expect(tuner.waitMs, 60);
  });

  test('偶发超时（未超阈值）不加档，乱序会打断降档', () {
    final tuner = AudioGateTuner(window: 4, cleanWindowsToLower: 1, stepMs: 60);
    tuner.reset(240);
    // 4 个事件里 1 次超时 = 25% > 20%，加档（阈值边界按 > 判断）。
    tuner.onEvent(gaveUp: true);
    tuner.onEvent(gaveUp: false);
    tuner.onEvent(gaveUp: false);
    final raised = tuner.onEvent(gaveUp: false);
    expect(raised, isTrue);

    // 干净窗口里只要出现过乱序，不算「干净」，不降档。
    tuner.reset(240);
    tuner.onEvent(gaveUp: false, reordered: true);
    expect(tuner.onEvent(gaveUp: false), isFalse);
    expect(tuner.waitMs, 240);
  });

  test('reset 把等待与统计一起复位，并做上下限钳位', () {
    final tuner = AudioGateTuner(minWaitMs: 60, maxWaitMs: 400);
    tuner.onEvent(gaveUp: true);
    tuner.reset(9999);
    expect(tuner.waitMs, 400);
    expect(tuner.pendingEvents, 0);
    tuner.reset(-5);
    expect(tuner.waitMs, 60);
  });
}
