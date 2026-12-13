import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../l10n/app_strings.dart';

/// 中继 / 信令服务配置区：服务地址 + 可选鉴权 Token。
class RelayUrlField extends StatefulWidget {
  final String initialValue;
  final ValueChanged<String> onSubmitted;
  final String tokenInitial;
  final ValueChanged<String> onTokenChanged;

  const RelayUrlField({
    super.key,
    required this.initialValue,
    required this.onSubmitted,
    required this.tokenInitial,
    required this.onTokenChanged,
  });

  @override
  State<RelayUrlField> createState() => _RelayUrlFieldState();
}

class _RelayUrlFieldState extends State<RelayUrlField> {
  late final TextEditingController _controller;
  late final TextEditingController _tokenController;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    _tokenController = TextEditingController(text: widget.tokenInitial);
  }

  @override
  void dispose() {
    _controller.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context).strings;
    return GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(strings.relayTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(strings.relayHint, style: theme.textTheme.labelSmall),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              hintText: AppStrings.relayUrlHint,
              isDense: true,
            ),
            onSubmitted: widget.onSubmitted,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tokenController,
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: strings.relayTokenLabel,
              hintText: strings.relayTokenHint,
              isDense: true,
            ),
            onSubmitted: widget.onTokenChanged,
          ),
        ],
      ),
    );
  }
}
