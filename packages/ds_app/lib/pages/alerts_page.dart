import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';
import 'shared_widgets.dart';

/// 告警页：系统通知流转 + 本地告警事件；两者皆空时居中提示。
class AlertsPage extends StatelessWidget {
  final MeshRepository repository;

  const AlertsPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final alerts = repository.alerts;
    final notifications = repository.notifications;
    final strings = AppLocalizations.of(context).strings;

    if (alerts.isEmpty && notifications.isEmpty) {
      return _CenterEmpty(
        icon: Icons.notifications_none,
        title: strings.emptyRemind,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notifications.isNotEmpty) ...[
            SectionHeader(title: strings.sectionNotify),
            ...notifications.map((n) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: NotificationTile(
                    notification: n,
                    sourceLabel: repository.displayNameOf(n.deviceId),
                  ),
                )),
          ],
          SectionHeader(title: strings.sectionAlert),
          if (alerts.isEmpty)
            EmptyHint(text: strings.emptyAlerts)
          else
            ...alerts.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AlertTile(
                    event: e,
                    sourceLabel: repository.displayNameOf(e.deviceId),
                  ),
                )),
        ],
      ),
    );
  }
}

/// 居中空态：大图标 + 标题。
class _CenterEmpty extends StatelessWidget {
  final IconData icon;
  final String title;

  const _CenterEmpty({
    required this.icon,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: DSTheme.textSecondary),
          const SizedBox(height: 16),
          Text(title, style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}
