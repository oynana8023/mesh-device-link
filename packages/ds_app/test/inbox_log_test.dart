import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/inbox/inbox_log.dart';

ClipboardEntry _clip(int timestamp, String peer) => ClipboardEntry(
      timestamp: timestamp,
      deviceId: peer,
      kind: ClipboardKind.text,
      text: 'c$timestamp',
    );

DeviceNotification _note(int timestamp, String peer) => DeviceNotification(
      timestamp: timestamp,
      deviceId: peer,
      appName: 'app',
      title: 'n$timestamp',
    );

void main() {
  test('追加最新在前，剪贴板与通知两类隔离', () {
    final inbox = InboxLog();
    inbox.addClipboard(_clip(1, 'p1'));
    inbox.addClipboard(_clip(2, 'p1'));
    inbox.addNotification(_note(3, 'p1'));

    expect(inbox.clipboard.first.timestamp, 2);
    expect(inbox.clipboard.last.timestamp, 1);
    expect(inbox.notifications.single.timestamp, 3);
  });

  test('超出容量上限淘汰最旧条目', () {
    final inbox = InboxLog();
    for (var i = 1; i <= maxInboxEntries + 1; i++) {
      inbox.addClipboard(_clip(i, 'p1'));
    }
    expect(inbox.clipboard.length, maxInboxEntries);
    expect(inbox.clipboard.first.timestamp, maxInboxEntries + 1);
    expect(inbox.clipboard.any((e) => e.timestamp == 1), isFalse);
  });

  test('removePeer 清空该对端剪贴板与通知，其他对端保留', () {
    final inbox = InboxLog();
    inbox.addClipboard(_clip(1, 'p1'));
    inbox.addClipboard(_clip(2, 'p2'));
    inbox.addNotification(_note(3, 'p1'));
    inbox.addNotification(_note(4, 'p2'));

    inbox.removePeer('p1');

    expect(inbox.clipboard.single.deviceId, 'p2');
    expect(inbox.notifications.single.deviceId, 'p2');
  });

  test('剪贴板同源重复条目去重，不同时间戳 / 不同设备保留', () {
    final inbox = InboxLog();
    // 重传 / 重连回放：设备、时间戳、内容完全一致，只入一条。
    inbox.addClipboard(const ClipboardEntry(
      timestamp: 100,
      deviceId: 'p1',
      kind: ClipboardKind.text,
      text: 'same',
    ));
    inbox.addClipboard(const ClipboardEntry(
      timestamp: 100,
      deviceId: 'p1',
      kind: ClipboardKind.text,
      text: 'same',
    ));
    expect(inbox.clipboard.length, 1);

    // 不同时间戳的同文本视为新一次复制，保留两条。
    inbox.addClipboard(const ClipboardEntry(
      timestamp: 200,
      deviceId: 'p1',
      kind: ClipboardKind.text,
      text: 'same',
    ));
    // 不同设备同时间戳同内容，各自保留。
    inbox.addClipboard(const ClipboardEntry(
      timestamp: 100,
      deviceId: 'p2',
      kind: ClipboardKind.text,
      text: 'same',
    ));
    expect(inbox.clipboard.length, 3);
  });

  test('通知同源重复去重，不同应用 / 标题保留', () {
    final inbox = InboxLog();
    inbox.addNotification(const DeviceNotification(
      timestamp: 100,
      deviceId: 'p1',
      appName: '消息',
      title: '提醒',
      body: '你好',
    ));
    inbox.addNotification(const DeviceNotification(
      timestamp: 100,
      deviceId: 'p1',
      appName: '消息',
      title: '提醒',
      body: '你好',
    ));
    expect(inbox.notifications.length, 1);

    inbox.addNotification(const DeviceNotification(
      timestamp: 100,
      deviceId: 'p1',
      appName: '消息',
      title: '新提醒',
      body: '你好',
    ));
    expect(inbox.notifications.length, 2);
  });

  test('同时间戳同文本不同剪贴板类型各自保留', () {
    final inbox = InboxLog();
    inbox.addClipboard(const ClipboardEntry(
      timestamp: 100,
      deviceId: 'p1',
      kind: ClipboardKind.text,
      text: 'same',
    ));
    inbox.addClipboard(const ClipboardEntry(
      timestamp: 100,
      deviceId: 'p1',
      kind: ClipboardKind.link,
      text: 'same',
    ));
    expect(inbox.clipboard.length, 2);
  });

  test('同时间戳同标题不同正文各自保留', () {
    final inbox = InboxLog();
    inbox.addNotification(const DeviceNotification(
      timestamp: 100,
      deviceId: 'p1',
      appName: '消息',
      title: '提醒',
      body: '正文 A',
    ));
    inbox.addNotification(const DeviceNotification(
      timestamp: 100,
      deviceId: 'p1',
      appName: '消息',
      title: '提醒',
      body: '正文 B',
    ));
    expect(inbox.notifications.length, 2);
  });

  test('剪贴板与通知视图返回不可变视图，外部修改抛错', () {
    final inbox = InboxLog();
    inbox.addClipboard(_clip(1, 'p1'));
    inbox.addNotification(_note(2, 'p1'));
    expect(
      () => inbox.clipboard.add(_clip(2, 'p1')),
      throwsUnsupportedError,
    );
    expect(
      () => inbox.notifications.add(_note(3, 'p1')),
      throwsUnsupportedError,
    );
  });
}
