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
    this.startedAt,
    this.finishedAt,
  });

  FileTransferTask copyWith({
    TransferStatus? status,
    int? transferredBytes,
    int? totalBytes,
    String? error,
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
        startedAt: startedAt,
        finishedAt: finishedAt ?? this.finishedAt,
      );

  /// 传输进度 0–1；总量为 0（未知）返回 null。
  double? get progress =>
      totalBytes == 0 ? null : transferredBytes / totalBytes;

  Map<String, dynamic> toJson() => {
        'taskId': taskId,
        'name': name,
        'remotePath': remotePath,
        'direction': direction.name,
        'status': status.name,
        'transferredBytes': transferredBytes,
        'totalBytes': totalBytes,
        'error': error,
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
        transferredBytes: asNumOr(json['transferredBytes'], 0).toInt(),
        totalBytes: asNumOr(json['totalBytes'], 0).toInt(),
        error: asStringOrNull(json['error']),
        startedAt: (json['startedAt'] is num
            ? (json['startedAt'] as num).toInt()
            : null),
        finishedAt: (json['finishedAt'] is num
            ? (json['finishedAt'] as num).toInt()
            : null),
      );
}
