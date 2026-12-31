import 'enum_decode.dart';

/// 文件传输方向。
enum TransferDirection {
  /// 从对端复制到本机（下载）。
  download,

  /// 从本机发送到对端（上传）。
  upload,
}

/// 文件传输状态。
enum TransferStatus {
  queued,
  transferring,
  paused,
  done,
  failed,
  canceled,
}

/// 实际承载这次传输的链路。
///
/// 只用于让界面说清"到底走的哪条路"，不参与协议协商：对端版本老了、字段缺失
/// 就回落 [TransferCarrier.unknown]，不影响传输本身。
enum TransferCarrier {
  /// 未知（旧版本对端、或任务还没开始发）。
  unknown,

  /// 独立 TCP 直连（64 KiB 分片，不挤信令通道）。
  directTcp,

  /// 信令通道分片（base64，8 KiB/片，对端没有文件端口时的回落）。
  signaling,
}

/// 一条跨设备文件传输任务（只读互访，仅浏览与复制）。
class FileTransferTask {
  final String taskId;
  final String name;
  final String remotePath;
  final TransferDirection direction;
  final TransferStatus status;
  final int transferredBytes;
  final int totalBytes;
  final String? error;
  final TransferCarrier carrier;
  final int? startedAt;
  final int? finishedAt;

  const FileTransferTask({
    required this.taskId,
    required this.name,
    required this.remotePath,
    required this.direction,
    this.status = TransferStatus.queued,
    this.transferredBytes = 0,
    this.totalBytes = 0,
    this.error,
    this.carrier = TransferCarrier.unknown,
    this.startedAt,
    this.finishedAt,
  });

  FileTransferTask copyWith({
    TransferStatus? status,
    int? transferredBytes,
    int? totalBytes,
    String? error,
    TransferCarrier? carrier,
    int? finishedAt,
  }) =>
      FileTransferTask(
        taskId: taskId,
        name: name,
        remotePath: remotePath,
        direction: direction,
        status: status ?? this.status,
        transferredBytes: transferredBytes ?? this.transferredBytes,
        totalBytes: totalBytes ?? this.totalBytes,
        error: error ?? this.error,
        carrier: carrier ?? this.carrier,
        startedAt: startedAt,
        finishedAt: finishedAt ?? this.finishedAt,
      );

  /// 传输进度 0–1；总量为 0（未知）返回 null。
  double? get progress {
    if (totalBytes <= 0) return null;
    final clamped = transferredBytes.clamp(0, totalBytes).toDouble();
    return clamped / totalBytes;
  }

  /// 平均速率（字节/秒）：仅在「已结束且有起止时间」时给出，未完成返回 null。
  ///
  /// 用平均而不是瞬时：任务卡是静态渲染，瞬时值需要定时刷新，反而更容易让
  /// 用户看到跳动的数字误判卡住。
  double? get averageBytesPerSecond {
    final from = startedAt;
    final to = finishedAt ?? startedAt;
    if (from == null || to == null || transferredBytes <= 0) return null;
    final elapsedMs = to - from;
    if (elapsedMs <= 0) return null;
    return transferredBytes * 1000 / elapsedMs;
  }

  Map<String, dynamic> toJson() => {
        'taskId': taskId,
        'name': name,
        'remotePath': remotePath,
        'direction': direction.name,
        'status': status.name,
        'transferredBytes': transferredBytes,
        'totalBytes': totalBytes,
        'error': error,
        'carrier': carrier.name,
        'startedAt': startedAt,
        'finishedAt': finishedAt,
      };

  factory FileTransferTask.fromJson(Map<String, dynamic> json) =>
      FileTransferTask(
        taskId: asStringOrNull(json['taskId']) ?? '',
        name: asStringOrNull(json['name']) ?? '',
        remotePath: asStringOrNull(json['remotePath']) ?? '',
        direction: decodeEnum(
          TransferDirection.values,
          asStringOrNull(json['direction']),
          TransferDirection.download,
        ),
        status: decodeEnum(
          TransferStatus.values,
          asStringOrNull(json['status']),
          TransferStatus.queued,
        ),
        transferredBytes: asNonNegativeInt(json['transferredBytes'], 0),
        totalBytes: asNonNegativeInt(json['totalBytes'], 0),
        error: asStringOrNull(json['error']),
        carrier: decodeEnum(
          TransferCarrier.values,
          asStringOrNull(json['carrier']),
          TransferCarrier.unknown,
        ),
        startedAt: asNullableNonNegativeInt(json['startedAt']),
        finishedAt: asNullableNonNegativeInt(json['finishedAt']),
      );
}
