import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';

/// 动作名 → 可读中文；未覆盖的动作原样展示，不臆造。
String auditActionLabel(String action) => switch (action) {
      'volumeSet' => '音量调节',
      'displayBrightnessSet' => '亮度调节',
      'displaySaturationSet' => '饱和度调节',
      'displayPower' => '亮屏 / 熄屏',
      'processLaunch' => '启动应用',
      'processTerminate' => '结束进程',
      'systemSleep' => '休眠',
      'systemRestart' => '重启',
      'systemWake' => '网络唤醒',
      'flashlightToggle' => '闪光灯',
      'ringPhone' => '响铃寻机',
      'capturePhoto' => '拍照',
      'peripheralStart' => '开启外设串流',
      'peripheralStop' => '关闭外设串流',
      'mediaPlayPause' => '播放 / 暂停',
      'mediaNext' => '下一首',
      'mediaPrevious' => '上一首',
      'mediaStop' => '停止媒体',
      'mediaMuteToggle' => '静音切换',
      'systemLock' => '锁屏',
      'systemLogoff' => '注销用户',
      'sendShortcut' => '快捷键',
      'runQuickAction' => '快捷动作',
      'scheduleAction' => '定时动作',
      'clipboardPush' => '推送剪贴板',
      'displaySwitch' => '切换显示器',
      'pointerMove' => '指针移动',
      'pointerTap' => '指针点击',
      'pointerScroll' => '滚轮滚动',
      'pointerDrag' => '指针拖拽',
      'keyText' => '输入文本',
      'uninstallApp' => '卸载应用',
      'fileCopy' => '文件传输',
      _ => action,
    };

/// 操作审计条目（只读）：动作、结果徽标、发起 / 被控、时间与通道。
class AuditTile extends StatelessWidget {
  final AuditEntry entry;

  /// 发起方 / 被控方展示名（应用层回落本机或设备标识）。
  final String? actorLabel;
  final String? targetLabel;

  const AuditTile({
    super.key,
    required this.entry,
    this.actorLabel,
    this.targetLabel,
  });

  Color get _resultColor => switch (entry.result) {
        AuditResult.success => DSTheme.success,
        AuditResult.denied => DSTheme.warning,
        AuditResult.failed => DSTheme.danger,
      };

  String get _resultLabel => switch (entry.result) {
        AuditResult.success => '成功',
        AuditResult.denied => '已拒绝',
        AuditResult.failed => '失败',
      };

  String _formatTime(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}/${dt.day} $h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = targetLabel ?? entry.targetDeviceId;
    final time = _formatTime(entry.timestamp);

    final subtitle = <String>[
      if (target.isNotEmpty) target,
      if (time.isNotEmpty) time,
      if (entry.channel != 'unknown' && entry.channel.isNotEmpty)
        entry.channel == 'lan' ? '局域网' : '中继',
    ];
    final detail = <String>[
      if (entry.errorCode != null && entry.errorCode!.isNotEmpty)
        '错误：${entry.errorCode}',
      if (entry.summary != null && entry.summary!.isNotEmpty) entry.summary!,
    ];

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        auditActionLabel(entry.action),
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: _resultColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(_resultLabel,
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: _resultColor)),
                    ),
                  ],
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle.join(' · '), style: theme.textTheme.labelSmall),
                ],
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(detail.join(' · '),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: DSTheme.textSecondary)),
                ],
              ],
            ),
          ),
          Icon(Icons.receipt_long, color: DSTheme.textSecondary, size: 18),
        ],
      ),
    );
  }
}
