import 'dart:io';

import 'package:ds_app/ds_app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('classifyWriteFailure', () {
    test('POSIX ENOSPC / Windows 磁盘满 都归到「空间不足」', () {
      for (final code in [28, 112, 39]) {
        final error = FileSystemException(
            '写不进去', '/tmp/a.part', OSError('no space', code));
        expect(classifyWriteFailure(error), TransferWriteFailure.noSpace,
            reason: 'code=$code');
      }
    });

    test('EACCES / EPERM / Windows 拒绝访问 都归到「没权限」', () {
      for (final code in [13, 1, 5]) {
        final error = FileSystemException(
            '写不进去', '/tmp/a.part', OSError('permission denied', code));
        expect(classifyWriteFailure(error), TransferWriteFailure.noPermission,
            reason: 'code=$code');
      }
    });

    test('其它错误码与不带 osError 的异常归到「未知」', () {
      expect(
          classifyWriteFailure(
              FileSystemException('x', '/tmp/a', OSError('io', 121))),
          TransferWriteFailure.unknown);
      expect(classifyWriteFailure(const FileSystemException('没有错误码')),
          TransferWriteFailure.unknown);
      expect(classifyWriteFailure(StateError('偏移不连续')),
          TransferWriteFailure.unknown);
    });

    test('文案与协议码一一对应，且本机 / 对端口径不同', () {
      expect(writeFailureCode(TransferWriteFailure.noSpace), 'noSpace');
      expect(
          writeFailureCode(TransferWriteFailure.noPermission), 'noPermission');
      expect(writeFailureCode(TransferWriteFailure.unknown), 'writeFailed');

      expect(writeFailureMessage(TransferWriteFailure.noSpace),
          contains('磁盘空间不足'));
      expect(
          peerWriteFailureMessage('writeFailed', 'noSpace'), startsWith('对端'));
      expect(peerWriteFailureMessage('writeFailed', 'noSpace'),
          contains('磁盘空间不足'));
      expect(peerWriteFailureMessage('writeFailed', 'noPermission'),
          contains('写入权限'));
    });

    test('旧版本对端只带 reason 不带 detail：仍能给出可读文案', () {
      expect(peerWriteFailureMessage('writeFailed', null), '对端写入失败，可重发续传');
      expect(peerWriteFailureMessage(null, null), isNotEmpty);
      expect(
          peerWriteFailureMessage('其它原因', 'noSpace'), '对端写入失败（磁盘满或权限不足），可重发续传');
    });
  });
}
