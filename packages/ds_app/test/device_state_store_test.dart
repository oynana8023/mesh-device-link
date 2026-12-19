import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/device_state/device_state_store.dart';

void main() {
  test('写入并按对端隔离读取四类快照', () {
    final store = DeviceStateStore();
    store.replaceDisplays('p1', const [DisplayInfo(id: 'd1', name: '屏')]);
    store.replaceMedia('p1', const MediaState(playing: true, title: '歌'));
    store.replaceSummary('p1', const SystemSummary(uptimeMs: 1000));
    store.setLatency('p1', 42);

    expect(store.displaysOf('p1').single.id, 'd1');
    expect(store.mediaOf('p1')?.title, '歌');
    expect(store.summaryOf('p1')?.uptimeMs, 1000);
    expect(store.latencyOf('p1'), 42);

    // 对端隔离：p2 无快照。
    expect(store.displaysOf('p2'), isEmpty);
    expect(store.mediaOf('p2'), isNull);
    expect(store.summaryOf('p2'), isNull);
    expect(store.latencyOf('p2'), isNull);
  });

  test('快照整体替换覆盖旧值', () {
    final store = DeviceStateStore();
    store.setLatency('p1', 10);
    store.setLatency('p1', 30);
    expect(store.latencyOf('p1'), 30);

    store.replaceDisplays('p1', const [DisplayInfo(id: 'a', name: '旧')]);
    store.replaceDisplays('p1', const [DisplayInfo(id: 'b', name: '新')]);
    expect(store.displaysOf('p1').single.id, 'b');
  });

  test('removePeer 清空该对端全部快照', () {
    final store = DeviceStateStore();
    store.replaceDisplays('p1', const [DisplayInfo(id: 'd', name: '屏')]);
    store.replaceMedia('p1', const MediaState(playing: true));
    store.replaceSummary('p1', const SystemSummary(uptimeMs: 5));
    store.setLatency('p1', 7);
    store.replaceMedia('p2', const MediaState(playing: false));

    store.removePeer('p1');

    expect(store.displaysOf('p1'), isEmpty);
    expect(store.mediaOf('p1'), isNull);
    expect(store.summaryOf('p1'), isNull);
    expect(store.latencyOf('p1'), isNull);
    // 其他对端保留。
    expect(store.mediaOf('p2')?.playing, isFalse);
  });

  test('空显示器列表覆盖旧非空快照，视图不可变', () {
    final store = DeviceStateStore();
    store.replaceDisplays('p1', const [DisplayInfo(id: 'd', name: '屏')]);
    store.replaceDisplays('p1', const []);
    expect(store.displaysOf('p1'), isEmpty);

    final displays = store.displaysOf('p1');
    expect(() => displays.add(const DisplayInfo(id: 'x', name: 'x')),
        throwsUnsupportedError);
  });
}
