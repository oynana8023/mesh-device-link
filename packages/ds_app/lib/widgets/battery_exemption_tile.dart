import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';

/// 电池优化白名单入口：Doze / 待机会掐掉后台网络，这一格让用户自己去系统里放行。
///
/// 应用**不能**自行豁免，只能拉起系统授权页；授权后回来这里会重新查一次状态，
/// 所以做成有状态组件，不在打开时一次定死。
class BatteryExemptionTile extends StatefulWidget {
  final MeshRepository repository;

  const BatteryExemptionTile({super.key, required this.repository});

  @override
  State<BatteryExemptionTile> createState() => _BatteryExemptionTileState();
}

class _BatteryExemptionTileState extends State<BatteryExemptionTile> {
  /// null = 还没查到（首次加载 / 无此机制）。
  bool? _ignoring;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final value = await widget.repository.batteryExemptionStatus();
    if (!mounted) return;
    setState(() {
      _ignoring = value;
      _loading = false;
    });
  }

  Future<void> _request() async {
    await widget.repository.requestBatteryExemption();
    if (!mounted) return;
    // 授权页在另一个界面，用户回来后才更新状态：post-frame 再查一次，
    // 顺手给个短暂延迟，避免系统还没落盘就查到旧值。
    await Future<void>.delayed(const Duration(milliseconds: 400));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.maybeOf(context)?.strings;
    final theme = Theme.of(context);
    final stateText = _loading
        ? '…'
        : _ignoring == null
            ? (strings?.batteryExemptUnsupported ?? '本机无此机制')
            : _ignoring!
                ? (strings?.batteryExemptOk ?? '已加入白名单')
                : (strings?.batteryExemptMissing ?? '未加入：锁屏后可能被断网');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                strings?.batteryExemptTitle ?? '后台不受电池优化限制',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(stateText, style: theme.textTheme.bodySmall),
            const SizedBox(width: 8),
            if (!_loading && _ignoring == false)
              OutlinedButton(
                onPressed: _request,
                child: Text(strings?.batteryExemptAction ?? '去授权'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          strings?.batteryExemptGuide ??
              '小米 / 华为 / OPPO / vivo 等还需在系统设置里允许「自启动」与「后台运行」，'
                  '否则系统仍可能冻结本应用。',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
