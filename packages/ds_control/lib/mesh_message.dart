import 'package:ds_protocol/ds_protocol.dart';

import 'ds_control.dart';

/// 中继 / 直连通道上的消息分类。
///
/// 除协议信封自带的 [PacketType] 外，进程、蓝牙、剪贴板、通知、媒体、
/// 显示器、系统摘要等扩展载荷也经同一通道投递，用下列 kind 区分。
class MeshMessageKind {
  static const telemetry = 'telemetry';

  /// 单键遥测补丁：系统音量 / 亮度被本机用户直接改动时的一条差量，
  /// 与 `telemetry` 整表快照不同，接收端只合并该键，不抹掉其它读数。
  static const telemetryPatch = 'telemetryPatch';
  static const command = 'command';
  static const ack = 'ack';
  static const pairing = 'pairing';
  static const capability = 'capability';
  static const processes = 'processes';
  static const bluetooth = 'bluetooth';
  static const clipboard = 'clipboard';
  static const notification = 'notification';
  static const media = 'media';
  static const displays = 'displays';
  static const summary = 'summary';

  /// 静态硬件规格快照（CPU / 主板 / 内存 / 显卡 / 磁盘 / 网卡 / 声卡 / 系统）。
  static const hardware = 'hardware';

  /// 对端目录浏览清单（只读互访）。
  static const fileList = 'fileList';

  /// 跨设备文件传输任务状态推送。
  static const fileTransfer = 'fileTransfer';

  /// 跨设备文件传输分片（载荷 base64，分片自带偏移/总长/CRC32）。
  static const fileChunk = 'fileChunk';

  /// 传输前探测：问对端「这个任务你已经收到多少字节」，用于断点续传。
  static const fileProbe = 'fileProbe';

  /// 探测应答：回「已收字节数」，发送端据此决定从哪个偏移开始发。
  static const fileProgress = 'fileProgress';

  /// 接收端叫停：载荷带 `taskId`，发送端在下一个分片边界停手（已发字节保留）。
  static const fileCancel = 'fileCancel';

  /// E2EE 握手 offer：发起方公钥 + 16 字节 salt 承诺。
  static const e2eeOffer = 'e2eeOffer';

  /// E2EE 握手 reply：应答方公钥 + 会话指纹（供发起方交叉校验）。
  static const e2eeReply = 'e2eeReply';

  /// E2EE 握手确认：发起方用派生出的会话密钥封一条确认串，应答方解开即双向一致。
  static const e2eeConfirm = 'e2eeConfirm';

  const MeshMessageKind._();
}

/// 构造命令载荷（控制端 → 被控端）。
///
/// 结构：`{ requestId, command, args }`；`requestId` 用于被控端回执匹配。
Map<String, dynamic> buildCommandPayload(
  DeviceCommand command,
  Map<String, dynamic> args,
  String requestId,
) =>
    {
      'requestId': requestId,
      'command': command.name,
      'args': args,
    };

/// 解析命令载荷；命令未知或结构非法时返回 null。
({DeviceCommand command, Map<String, dynamic> args, String requestId})?
    parseCommandPayload(Map<String, dynamic> payload) {
  final commandName = payload['command'];
  final requestId = payload['requestId'];
  if (commandName is! String || requestId is! String || requestId.isEmpty) {
    return null;
  }
  DeviceCommand command;
  try {
    command = DeviceCommand.values.byName(commandName);
  } catch (_) {
    return null;
  }
  final rawArgs = payload['args'];
  final args = rawArgs is Map<String, dynamic> ? rawArgs : <String, dynamic>{};
  return (command: command, args: args, requestId: requestId);
}

/// 构造回执载荷（被控端 → 控制端）。
///
/// 结构：`{ requestId, receipt: { success, errorCode, message, data? } }`。
Map<String, dynamic> buildAckPayload(
        String requestId, CommandReceipt receipt) =>
    {
      'requestId': requestId,
      'receipt': {
        'success': receipt.success,
        'errorCode': receipt.errorCode,
        'message': receipt.message,
        if (receipt.data != null) 'data': receipt.data,
      },
    };

/// 解析回执载荷；结构非法时返回 null。
(String requestId, CommandReceipt receipt)? parseAckPayload(
  Map<String, dynamic> payload,
) {
  final requestId = payload['requestId'];
  final rawReceipt = payload['receipt'];
  if (requestId is! String || requestId.isEmpty || rawReceipt is! Map) {
    return null;
  }
  final rawData = rawReceipt['data'];
  final receipt = CommandReceipt(
    success: rawReceipt['success'] == true,
    errorCode: asStringOrNull(rawReceipt['errorCode']),
    message: asStringOrNull(rawReceipt['message']),
    data: rawData is Map ? rawData.cast<String, dynamic>() : null,
  );
  return (requestId, receipt);
}
