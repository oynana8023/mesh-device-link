import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../inbound_consent.dart';
import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';

/// 入站外设授权闸门：对端要征用本机摄像头 / 麦克风 / 喇叭时，主动弹窗问一句
/// 「同意还是拒绝」——这是「手机当电脑音响」这条链路里用户看得到的那一步。
///
/// 只负责询问与转发决策，采集 / 回放仍由仓库与侧车承接；用户点拒绝会立刻回
/// 停止信令，不留半开会话。已问过的会话 ID 记在内部集合里，不重复弹。
class InboundConsentGate extends StatefulWidget {
  final MeshRepository repository;
  final Widget child;

  const InboundConsentGate({
    super.key,
    required this.repository,
    required this.child,
  });

  @override
  State<InboundConsentGate> createState() => _InboundConsentGateState();
}

class _InboundConsentGateState extends State<InboundConsentGate> {
  /// 已询问过的会话 ID；同意 / 拒绝都算问过。
  final Set<String> _asked = {};

  /// 弹窗进行中标记，避免监听回调重入叠出多个对话框。
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    widget.repository.addListener(_onRepositoryChanged);
    // 首帧后补一次：监听器只接后续变更，先进来的待决策会话要靠这一下捞出来。
    WidgetsBinding.instance.addPostFrameCallback((_) => _onRepositoryChanged());
  }

  @override
  void didUpdateWidget(InboundConsentGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_onRepositoryChanged);
      widget.repository.addListener(_onRepositoryChanged);
    }
  }

  @override
  void dispose() {
    widget.repository.removeListener(_onRepositoryChanged);
    super.dispose();
  }

  void _onRepositoryChanged() {
    if (!mounted || _showing) return;
    final session = firstPendingInboundSession(
      widget.repository.pendingInboundPeripherals,
      _asked,
    );
    if (session == null) return;
    final peerId = session.peerId;
    if (peerId == null) return;
    _asked.add(session.sessionId);
    _showing = true;
    unawaited(_ask(peerId, session.role));
  }

  Future<void> _ask(String peerId, PeripheralRole role) async {
    final strings = AppLocalizations.maybeOf(context)?.strings;
    final roleLabel =
        UiLocalizations.maybeOf(context)?.strings.peripheralRoleLabel(role) ??
            peripheralRoleLabel(role);
    final peerName = widget.repository.peerLabel(peerId);
    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings?.inboundConsentTitle ?? '外设使用请求'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(strings?.inboundConsentBody(peerName, roleLabel) ??
                '$peerName 想使用本机的$roleLabel'),
            const SizedBox(height: 8),
            Text(
              strings?.inboundConsentHint ?? '同意后，对端的声音 / 画面会经本机输出；随时可在概览页关掉。',
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings?.inboundConsentReject ?? '拒绝'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings?.inboundConsentAccept ?? '同意'),
          ),
        ],
      ),
    );
    _showing = false;
    if (!mounted) return;
    if (allow == true) {
      widget.repository.acceptInboundPeripheral(peerId, role);
    } else {
      await widget.repository.rejectInboundPeripheral(peerId, role);
    }
    // 处理完这一条，可能还有别的会话排着，接着问。
    _onRepositoryChanged();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
