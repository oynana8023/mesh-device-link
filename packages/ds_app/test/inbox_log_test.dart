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
}
