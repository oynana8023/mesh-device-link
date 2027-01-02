import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';
import 'shared_widgets.dart';

/// 自定义快捷动作管理：列出现有动作（可删除）并提供新增表单。
///
/// 动作仅保存在本机；是否真正执行取决于对端能力与权限，未落地命令在面板入口处已置灰。
class QuickActionEditorDialog extends StatefulWidget {
  final MeshRepository repository;

  const QuickActionEditorDialog({required this.repository});

  @override
  State<QuickActionEditorDialog> createState() =>
      _QuickActionEditorDialogState();
}

class _QuickActionEditorDialogState extends State<QuickActionEditorDialog> {
  final _label = TextEditingController();
  final _target = TextEditingController();
  final _key = TextEditingController();
  QuickActionKind _kind = QuickActionKind.shortcut;
  bool _ctrl = false;
  bool _alt = false;
  bool _shift = false;
  bool _meta = false;

  @override
  void initState() {
    super.initState();
    // 文本改动需触发重建，使保存按钮随表单有效性实时刷新。
    _label.addListener(_onControllerChanged);
    _target.addListener(_onControllerChanged);
    _key.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _label.removeListener(_onControllerChanged);
    _target.removeListener(_onControllerChanged);
    _key.removeListener(_onControllerChanged);
    _label.dispose();
    _target.dispose();
    _key.dispose();
    super.dispose();
  }

  bool _canSave() {
    if (_label.text.trim().isEmpty) return false;
    if (_kind == QuickActionKind.shortcut) {
      return _key.text.trim().isNotEmpty;
    }
    final target = _target.text.trim();
    if (target.isEmpty) return false;
    if (_kind == QuickActionKind.runCommand) {
      // 命令只能指向本机已登记的白名单条目，否则保存也没法执行。
      return widget.repository.settings.commandWhitelist
          .any((entry) => entry.id == target);
    }
    return true;
  }

  /// 白名单条目换了要清掉旧 target，避免留下指向已删除条目的动作。
  void _selectCommandId(String? id) {
    setState(() {
      _target.text = id ?? '';
    });
  }

  void _save() {
    final label = _label.text.trim();
    if (label.isEmpty || !_canSave()) return;

    ShortcutChord? chord;
    String? target;
    if (_kind == QuickActionKind.shortcut) {
      chord = ShortcutChord(
        ctrl: _ctrl,
        alt: _alt,
        shift: _shift,
        meta: _meta,
        key: _key.text.trim(),
      );
    } else {
      target = _target.text.trim();
    }

    widget.repository.addQuickAction(QuickAction(
      id: '',
      label: label,
      kind: _kind,
      shortcut: chord,
      target: target,
    ));

    _label.clear();
    _target.clear();
    _key.clear();
    setState(() {
      _ctrl = _alt = _shift = _meta = false;
      _kind = QuickActionKind.shortcut;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = widget.repository.quickActions;
    final commands = widget.repository.settings.commandWhitelist;
    final strings = AppLocalizations.of(context).strings;

    return AlertDialog(
      title: Text(strings.quickActionTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (actions.isEmpty)
                EmptyHint(text: strings.quickActionEmpty)
              else
                ...actions.map((a) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GlassPanel(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(a.label,
                                      style: theme.textTheme.titleMedium,
                                      overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 2),
                                  Text(
                                    a.shortcut?.label ?? a.target ?? '',
                                    style: theme.textTheme.labelSmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            Text(strings.quickActionKindLabel(a.kind),
                                style: theme.textTheme.labelSmall),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: strings.quickActionDelete,
                              onPressed: () {
                                widget.repository.removeQuickAction(a.id);
                                setState(() {});
                              },
                              icon: const Icon(Icons.delete_outline,
                                  color: DSTheme.danger, size: 20),
                            ),
                          ],
                        ),
                      ),
                    )),
              const SizedBox(height: 12),
              TextField(
                controller: _label,
                decoration: InputDecoration(
                  labelText: strings.quickNameLabel,
                  hintText: strings.quickNameHint,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<QuickActionKind>(
                initialValue: _kind,
                decoration: InputDecoration(
                  labelText: strings.quickKindLabel,
                  isDense: true,
                ),
                items: [
                  for (final k in QuickActionKind.values)
                    DropdownMenuItem(
                      value: k,
                      child: Text(strings.quickActionKindLabel(k)),
                    ),
                ],
                onChanged: (v) => setState(() => _kind = v ?? _kind),
              ),
              if (_kind == QuickActionKind.shortcut) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _key,
                  decoration: InputDecoration(
                    labelText: strings.quickKeyLabel,
                    hintText: strings.quickKeyHint,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _ModifierCheck(
                      label: 'Ctrl',
                      value: _ctrl,
                      onChanged: (v) => setState(() => _ctrl = v),
                    ),
                    _ModifierCheck(
                      label: 'Alt',
                      value: _alt,
                      onChanged: (v) => setState(() => _alt = v),
                    ),
                    _ModifierCheck(
                      label: 'Shift',
                      value: _shift,
                      onChanged: (v) => setState(() => _shift = v),
                    ),
                    _ModifierCheck(
                      label: 'Meta',
                      value: _meta,
                      onChanged: (v) => setState(() => _meta = v),
                    ),
                  ],
                ),
              ] else if (_kind == QuickActionKind.runCommand) ...[
                const SizedBox(height: 12),
                if (commands.isEmpty)
                  Text(
                    strings.quickTargetCommandEmpty,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.textSecondary),
                  )
                else ...[
                  DropdownButtonFormField<String>(
                    initialValue:
                        commands.any((e) => e.id == _target.text.trim())
                            ? _target.text.trim()
                            : null,
                    decoration: InputDecoration(
                      labelText: strings.quickTargetCommand,
                      helperText: strings.quickTargetCommandHint,
                      isDense: true,
                    ),
                    items: [
                      for (final entry in commands)
                        DropdownMenuItem(
                          value: entry.id,
                          child: Text(
                            entry.label.isEmpty
                                ? entry.id
                                : '${entry.label} · ${entry.id}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _selectCommandId,
                  ),
                ],
              ] else ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _target,
                  decoration: InputDecoration(
                    labelText: switch (_kind) {
                      QuickActionKind.launchApp => strings.quickTargetApp,
                      QuickActionKind.openUrl => strings.quickTargetUrl,
                      _ => strings.quickTargetShortcut,
                    },
                    isDense: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.actionClose),
        ),
        ElevatedButton(
          onPressed: _canSave() ? _save : null,
          child: Text(strings.actionAdd),
        ),
      ],
    );
  }
}

/// 修饰键勾选行：Ctrl / Alt / Shift / Meta。
class _ModifierCheck extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ModifierCheck({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: value,
          onChanged: (v) => onChanged(v ?? false),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
