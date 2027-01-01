import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart'
    show FileTransferTask, TransferCarrier, TransferDirection, TransferStatus;
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../files/folder_send_plan.dart';
import '../files/local_file_picker.dart';
import '../files/local_folder_picker.dart';
import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';
import 'page_common.dart';
import 'shared_widgets.dart';

/// 文件页：共享目录、传输任务、剪贴板收件（只读互访）。
class FilesPage extends StatelessWidget {
  final MeshRepository repository;

  /// 发送实现：默认走仓库（分片 + CRC + 续传）。留这个接缝是为了让界面
  /// 层能在不碰真实文件 I/O 的前提下被测试，而不是把磁盘读写塞进 widget 测试。
  final Future<FileTransferTask?> Function(String peerId, String localPath)?
      sendFile;

  /// 带自定义文件名的发送实现：目录发送要用它把 `根目录_相对路径` 传给对端。
  /// 与 [sendFile] 分开是给测试留的接缝——原有单文件测试的回调不用改签名。
  final Future<FileTransferTask?> Function(String peerId, String localPath,
      String remoteName, String relativePath)? sendNamed;

  /// 目录扫描实现：默认真实递归 [FolderSendPlan.build]。抽出来是因为 widget
  /// 测试跑在 fake-async 下，真实磁盘 I/O 的完成回调不会被 pump 推出去，会挂死。
  final Future<FolderSendPlan> Function(String rootPath)? scanFolder;

  const FilesPage({
    required this.repository,
    this.sendFile,
    this.sendNamed,
    this.scanFolder,
  });

  Future<void> _sendLocalClipboard(BuildContext context) async {
    final pid = repository.selectedPeer?.device.deviceId;
    if (pid == null) return;
    final strings = AppLocalizations.of(context).strings;
    final ok = await repository.shareLocalClipboard(pid);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content:
              Text(ok ? strings.clipboardSent : strings.clipboardEmptyLocal)),
    );
  }

  /// 发送本机文件：先弹系统文件选择器；平台没有实现端（或缺插件）时
  /// 退化成「填路径」，不让按钮点了没反应。
  Future<void> _pickLocalFile(BuildContext context) async {
    final peerId = repository.selectedPeer?.device.deviceId;
    if (peerId == null) {
      final strings = AppLocalizations.of(context).strings;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.transferNeedPeer)),
      );
      return;
    }
    List<String> paths;
    try {
      paths = await LocalFilePicker.pickMany();
    } catch (_) {
      // 平台无实现端：退回手填路径。
      if (!context.mounted) return;
      await _sendLocalFile(context);
      return;
    }
    if (paths.isEmpty) return; // 用户取消，不打扰
    if (!context.mounted) return;
    await _sendPaths(context, paths);
  }

  /// 发送整个文件夹：递归展开成本机路径清单，名字拍平成 `根目录_相对路径`，
  /// 再串行走已有的分片 + CRC + 续传链路。
  ///
  /// 目录不能直接"一个文件发过去"：协议只传字节，接收端也只会把内容落进自己
  /// 的收件箱。所以这里在发送侧就完成展开与命名，接收侧不需要建目录、也不需要
  /// 新增协议字段；代价是目录层级被拍平，文件名里带上了它原来的位置。
  Future<void> _pickLocalFolder(BuildContext context) async {
    final strings = AppLocalizations.of(context).strings;
    final peerId = repository.selectedPeer?.device.deviceId;
    if (peerId == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(strings.transferNeedPeer)));
      return;
    }
    String? folder;
    try {
      folder = await LocalFolderPicker.pick();
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.settingTransferInboxUnsupported)));
      return;
    }
    if (folder == null) return;
    if (!context.mounted) return;

    final scan = scanFolder ?? FolderSendPlan.build;
    final plan = await scan(folder);
    if (!context.mounted) return;
    if (plan.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.transferFolderEmpty(plan.rootName))),
      );
      return;
    }

    final named = sendNamed ??
        (String peerId, String path, String remoteName, String relativePath) =>
            repository.sendFileToPeer(peerId, path,
                remoteName: remoteName, remoteRelPath: relativePath);
    var started = 0;
    for (final entry in plan.entries) {
      final task = await named(
          peerId, entry.localPath, entry.remoteName, entry.relativePath);
      if (task != null) started += 1;
      if (!context.mounted) return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(strings.transferFolderStarted(
            started, plan.skippedCount, plan.truncated)),
      ),
    );
  }

  /// 批量发送：选了几个就按顺序逐个发，全部走同一条分片 + CRC + 续传链路。
  ///
  /// 逐个串行而不是并发：同一条对端连接上并发发多份会让接收侧的分片装配互相
  /// 抢偏移；串行也让进度条一项一项往前走，用户看得懂。
  Future<void> _sendPaths(BuildContext context, List<String> paths) async {
    if (paths.length == 1) {
      await _sendPath(context, paths.single);
      return;
    }
    final strings = AppLocalizations.of(context).strings;
    final peerId = repository.selectedPeer?.device.deviceId;
    if (peerId == null) return;
    final send = sendFile ?? repository.sendFileToPeer;
    var started = 0;
    var missing = 0;
    for (final path in paths) {
      final task = await send(peerId, path);
      if (task == null) {
        missing += 1;
      } else {
        started += 1;
      }
      if (!context.mounted) return;
    }
    final message = missing == 0
        ? strings.transferStartedCount(started)
        : strings.transferStartedPartial(started, missing);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 真正发出：建任务、走分片 + CRC + 续传，并按结果提示。
  Future<void> _sendPath(BuildContext context, String path) async {
    final strings = AppLocalizations.of(context).strings;
    final peerId = repository.selectedPeer?.device.deviceId;
    if (peerId == null) return;
    final task = await (sendFile ?? repository.sendFileToPeer)(peerId, path);
    if (!context.mounted) return;
    final message = task == null
        ? strings.transferSourceMissing
        : '${strings.transferStarted} · ${task.name}';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 手填路径入口（重发预填、选择器不可用时的兜底）。
  Future<void> _sendLocalFile(BuildContext context,
      {String initialPath = ''}) async {
    final strings = AppLocalizations.of(context).strings;
    final peerId = repository.selectedPeer?.device.deviceId;
    if (peerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.transferNeedPeer)),
      );
      return;
    }
    final controller = TextEditingController(text: initialPath);
    final path = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.transferSendFile),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: strings.transferPathHint),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: Text(strings.transferSendAction),
          ),
        ],
      ),
    );
    if (path == null || path.isEmpty) return;
    await _sendPath(context, path);
  }

  /// 清理已结束的传输记录（完成 / 失败 / 取消）；正在传的不动。
  void _clearFinished(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final removed = repository.clearFinishedTransfers();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(removed > 0
            ? strings.transferClearedCount(removed)
            : strings.transferClearedNone),
      ),
    );
  }

  /// 请求取消正在传的那条：上传在下个分片边界停下，下载则叫停对端；
  /// 两种都保留已传字节，重发即续传。
  void _cancelTransfer(BuildContext context, String taskId) {
    final strings = AppLocalizations.of(context).strings;
    final ok = repository.cancelTransfer(taskId);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? strings.transferCancelHint : strings.transferRetry),
      ),
    );
  }

  /// 打开收到的文件：成功就交给系统，失败如实提示，不假装"已经帮你打开了"。
  Future<void> _openLocalPath(BuildContext context, String path) async {
    final strings = AppLocalizations.of(context).strings;
    final ok = await repository.openLocalPath(path);
    if (!context.mounted) return;
    if (ok) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.transferOpenUnsupported)),
    );
  }

  /// 把已收完的文件导到用户在系统选择器里挑的文件夹（安卓 SAF）。
  Future<void> _exportToSafInbox(
    BuildContext context,
    MeshRepository repository,
    String taskId,
  ) async {
    final strings = AppLocalizations.of(context).strings;
    final display = await repository.exportTransferToIncomingDir(taskId);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          display == null
              ? strings.transferExportSafFailed
              : '${strings.transferExportSafDone}：$display',
        ),
      ),
    );
  }

  void _copyToLocal(BuildContext context, String? text) {
    if (text == null || text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    final strings = AppLocalizations.of(context).strings;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.clipboardCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final peer = repository.selectedPeer;
    final dir = peer == null ? null : repository.dirOf(peer.device.deviceId);
    final transfers = repository.transfers;
    final hasFinished = transfers.any((t) =>
        t.status == TransferStatus.done ||
        t.status == TransferStatus.failed ||
        t.status == TransferStatus.canceled);
    final strings = AppLocalizations.of(context).strings;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: strings.sectionDir),
          if (dir == null || dir.entries.isEmpty)
            EmptyHint(text: strings.emptyDir)
          else
            ...dir.entries.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FileBrowseTile(entry: e),
                )),
          SectionHeader(
            title: strings.sectionTransfer,
            trailing: Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => _pickLocalFolder(context),
                  icon: const Icon(Icons.drive_folder_upload, size: 18),
                  label: Text(strings.transferSendFolder),
                ),
                TextButton.icon(
                  onPressed: () => _pickLocalFile(context),
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: Text(strings.transferSendFile),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                const Icon(Icons.folder_open, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${strings.transferInboxHint}：${repository.transferInbox.path}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
          if (hasFinished)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _clearFinished(context),
                  icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                  label: Text(strings.transferClearFinished),
                ),
              ),
            ),
          if (transfers.isEmpty)
            EmptyHint(text: strings.emptyTransfer)
          else
            ...transfers.map((t) {
              final byteText = t.totalBytes > 0
                  ? '${t.transferredBytes > 0 ? formatBytes(t.transferredBytes) : '0 B'} / ${formatBytes(t.totalBytes)}'
                  : t.transferredBytes > 0
                      ? formatBytes(t.transferredBytes)
                      : '';
              final speed = t.averageBytesPerSecond;
              final meta = <String>[
                strings.transferDirectionLabel(t.direction),
                byteText,
                if (speed != null) '${formatBytes(speed.round())}/s',
              ].where((s) => s.isNotEmpty).join(' · ');
              final carrierText = switch (t.carrier) {
                TransferCarrier.directTcp => strings.transferCarrierDirect,
                TransferCarrier.signaling => strings.transferCarrierSignaling,
                TransferCarrier.unknown => '',
              };
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GlassPanel(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.file_copy, color: DSTheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(t.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                ),
                                if (carrierText.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  _CarrierBadge(text: carrierText),
                                ],
                              ],
                            ),
                            Text(strings.transferStatusLabel(t.status),
                                style: Theme.of(context).textTheme.labelSmall),
                            if (meta.isNotEmpty)
                              Text(meta,
                                  style:
                                      Theme.of(context).textTheme.labelSmall),
                            if (t.error != null && t.error!.isNotEmpty)
                              Text(t.error!,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(color: DSTheme.danger)),
                          ],
                        ),
                      ),
                      if (t.status == TransferStatus.transferring)
                        TextButton(
                          onPressed: () => _cancelTransfer(context, t.taskId),
                          child: Text(strings.transferCancel),
                        ),
                      if (t.status == TransferStatus.done &&
                          t.direction == TransferDirection.download &&
                          t.remotePath.isNotEmpty) ...[
                        TextButton(
                          onPressed: () =>
                              _openLocalPath(context, t.remotePath),
                          child: Text(strings.transferOpen),
                        ),
                        if (repository.safIncomingDir.available)
                          TextButton(
                            onPressed: () => _exportToSafInbox(
                                context, repository, t.taskId),
                            child: Text(strings.transferExportSaf),
                          ),
                      ],
                      if (t.status == TransferStatus.failed &&
                          t.direction == TransferDirection.upload &&
                          t.remotePath.isNotEmpty)
                        TextButton(
                          onPressed: () => _sendLocalFile(context,
                              initialPath: t.remotePath),
                          child: Text(strings.transferRetry),
                        ),
                      if (t.progress != null)
                        Text('${(t.progress! * 100).toStringAsFixed(0)}%',
                            style: Theme.of(context).textTheme.bodyMedium),
                    ],
                  ),
                ),
              );
            }),
          SectionHeader(
            title: strings.sectionClipboard,
            trailing: peer == null
                ? null
                : IconButton(
                    onPressed: () => _sendLocalClipboard(context),
                    icon: const Icon(Icons.send_outlined, size: 18),
                    tooltip: strings.clipboardSendLocal,
                  ),
          ),
          if (repository.clipboard.isEmpty)
            EmptyHint(text: strings.emptyClipboard)
          else
            ...repository.clipboard.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipboardTile(
                    entry: c,
                    sourceLabel: repository.displayNameOf(c.deviceId),
                    onTap: () => _copyToLocal(context, c.text),
                  ),
                )),
        ],
      ),
    );
  }
}

/// 传输卡上的链路小标：告诉用户这一份是直连 TCP 还是回落走信令分片。
class _CarrierBadge extends StatelessWidget {
  final String text;

  const _CarrierBadge({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: DSTheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: DSTheme.primary),
      ),
    );
  }
}
