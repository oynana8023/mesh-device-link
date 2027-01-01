import 'dart:io';

/// 传输写入失败的归类：把「为什么写不进去」翻译成用户能照着做的动作。
///
/// 三种足够用：磁盘满要去清空间、没权限要去改目录、其它统称未知失败。
/// 分类只看 [FileSystemException] 的 `osError`，不看消息文本——各平台措辞不一样，
/// 靠字符串匹配迟早出错。
enum TransferWriteFailure {
  /// 磁盘 / 分区写满（ENOSPC）。
  noSpace,

  /// 没有写权限（EACCES / EPERM）。
  noPermission,

  /// 其它 IO 失败：只报原文，不替用户瞎猜。
  unknown,
}

/// 归类一次写入失败。
///
/// Windows 的 `ERROR_DISK_FULL = 112`、`ERROR_HANDLE_DISK_FULL = 39`，
/// `ERROR_ACCESS_DENIED = 5`；POSIX 的 `ENOSPC = 28`、`EACCES = 13`、
/// `EPERM = 1`。两边都认，是因为同一份 Dart 代码要跑在 Android 与 Windows 上。
TransferWriteFailure classifyWriteFailure(Object error) {
  int? code;
  if (error is FileSystemException) {
    code = error.osError?.errorCode;
  }
  switch (code) {
    case 28: // ENOSPC
    case 112: // ERROR_DISK_FULL
    case 39: // ERROR_HANDLE_DISK_FULL
      return TransferWriteFailure.noSpace;
    case 13: // EACCES
    case 1: // EPERM
    case 5: // ERROR_ACCESS_DENIED
      return TransferWriteFailure.noPermission;
  }
  return TransferWriteFailure.unknown;
}

/// 本机这一侧的说明（写进本机任务 `error`，界面直接展示）。
String writeFailureMessage(TransferWriteFailure failure) {
  switch (failure) {
    case TransferWriteFailure.noSpace:
      return '磁盘空间不足，写入失败（清出空间后可重发续传）';
    case TransferWriteFailure.noPermission:
      return '没有写入权限，写入失败（换个收件目录后可重发续传）';
    case TransferWriteFailure.unknown:
      return '写入失败，可重发续传';
  }
}

/// 归类对应的协议码：随 `fileCancel` 的 `reason` 一起发给发送端，
/// 让对面也显示同一句原因，而不是笼统的「对端写入失败」。
String writeFailureCode(TransferWriteFailure failure) {
  switch (failure) {
    case TransferWriteFailure.noSpace:
      return 'noSpace';
    case TransferWriteFailure.noPermission:
      return 'noPermission';
    case TransferWriteFailure.unknown:
      return 'writeFailed';
  }
}

/// 发送端按协议码取本机文案：`reason` 是 `writeFailed` 时再细看 `detail`。
String peerWriteFailureMessage(String? reason, String? detail) {
  final failure = switch (detail) {
    'noSpace' => TransferWriteFailure.noSpace,
    'noPermission' => TransferWriteFailure.noPermission,
    _ => TransferWriteFailure.unknown,
  };
  // 兼容旧版本：只带 reason 不带 detail，退化成「未知写入失败」。
  if (reason != 'writeFailed') return '对端写入失败（磁盘满或权限不足），可重发续传';
  return '对端${writeFailureMessage(failure)}';
}
