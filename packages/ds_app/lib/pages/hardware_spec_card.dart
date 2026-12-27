import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import 'page_common.dart';
import 'shared_widgets.dart';

/// 静态硬件信息分组卡片：按处理器 / 主板 / 内存 / 显卡 / 磁盘 / 网络 / 音频 /
/// 系统分组渲染键值行。硬件快照尚未上报或为空时显示空态提示。
///
/// 采集不到的字段保持 null / 空串，渲染时跳过；不展示估算占位值。
class HardwareSpecCard extends StatelessWidget {
  final HardwareInfo? hardware;
  final AppStringsDictionary strings;

  const HardwareSpecCard({
    super.key,
    required this.hardware,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    final hw = hardware;
    if (hw == null || hw.isEmpty) {
      return EmptyHint(text: strings.hwEmpty);
    }

    final groups = <Widget>[];

    final cpu = hw.cpu;
    if (cpu != null) {
      groups.add(_group(
        context,
        strings.hwProcessor,
        rows: [
          _InfoRow(label: strings.hwFieldModel, value: cpu.modelName),
          _InfoRow(label: strings.hwFieldCores, value: _cpuCores(cpu)),
          _InfoRow(label: strings.hwFieldClock, value: _clock(cpu.maxClockMhz)),
          _InfoRow(label: strings.hwFieldArch, value: cpu.architecture),
        ],
      ));
    }

    final board = hw.board;
    if (board != null) {
      groups.add(_group(
        context,
        strings.hwBoard,
        rows: [
          _InfoRow(label: strings.hwFieldVendor, value: board.manufacturer),
          _InfoRow(label: strings.hwFieldModel, value: board.product),
          _InfoRow(label: strings.hwFieldVersion, value: board.version),
          _InfoRow(label: strings.hwFieldBios, value: board.biosVersion),
        ],
      ));
    }

    final memory = hw.memory;
    if (memory != null) {
      groups.add(_group(
        context,
        strings.hwMemory,
        rows: [
          _InfoRow(
              label: strings.hwFieldCapacity,
              value: formatBytes(memory.totalBytes)),
          ...memory.modules.expand((m) => [
                _InfoRow(
                  label: strings.hwFieldVendor,
                  value: [m.manufacturer, m.partNumber]
                      .where((s) => s.isNotEmpty)
                      .join(' · '),
                ),
                _InfoRow(
                  label: strings.hwFieldFreq,
                  value: [
                    memoryTypeName(m.memoryTypeCode),
                    formatBytes(m.capacityBytes),
                    m.speedMhz != null ? '${m.speedMhz} MHz' : '',
                  ].where((s) => s.isNotEmpty).join(' · '),
                ),
                _InfoRow(label: strings.hwFieldSlot, value: m.slot),
              ]),
        ],
      ));
    }

    if (hw.gpus.isNotEmpty) {
      groups.add(_group(
        context,
        strings.hwGpu,
        rows: [
          ...hw.gpus.map((g) => _InfoRow(
                label: strings.hwFieldModel,
                value: [
                  g.name,
                  g.vendor.isNotEmpty ? g.vendor : gpuVendorFromModel(g.name),
                ].where((s) => s.isNotEmpty).join(' · '),
              )),
          ...hw.gpus.expand((g) => [
                _InfoRow(
                    label: strings.hwFieldVram,
                    value: formatBytes(g.adapterMemoryMb != null
                        ? g.adapterMemoryMb! * 1024 * 1024
                        : null)),
                _InfoRow(label: strings.hwFieldDriver, value: g.driverVersion),
              ]),
        ],
      ));
    }

    if (hw.disks.isNotEmpty) {
      groups.add(_group(
        context,
        strings.hwDisk,
        rows: [
          ...hw.disks.map((d) => _InfoRow(
                label: strings.hwFieldModel,
                value: [d.model, d.interfaceType]
                    .where((s) => s.isNotEmpty)
                    .join(' · '),
              )),
          ...hw.disks.expand((d) => [
                _InfoRow(
                    label: strings.hwFieldCapacity,
                    value: formatBytes(d.capacityBytes)),
                _InfoRow(label: strings.hwFieldHealth, value: d.health),
              ]),
        ],
      ));
    }

    if (hw.networks.isNotEmpty) {
      groups.add(_group(
        context,
        strings.hwNetwork,
        rows: [
          ...hw.networks.map((n) => _InfoRow(
                label: strings.hwFieldModel,
                value: [
                  n.name,
                  _kindLabel(n.kind),
                  _netState(n.connected, strings),
                ].where((s) => s.isNotEmpty).join(' · '),
              )),
          ...hw.networks.map((n) => _InfoRow(
                label: strings.hwFieldSpeed,
                value: _netSpeed(n.speedBps),
              )),
          ...hw.networks.map(
              (n) => _InfoRow(label: strings.hwFieldMac, value: n.macAddress)),
        ],
      ));
    }

    if (hw.audio.isNotEmpty) {
      groups.add(_group(
        context,
        strings.hwAudio,
        rows: hw.audio
            .map((a) => _InfoRow(label: strings.hwFieldModel, value: a.name))
            .toList(),
      ));
    }

    if (hw.monitors.isNotEmpty) {
      groups.add(_group(
        context,
        strings.hwMonitor,
        rows: [
          ...hw.monitors.expand((m) => [
                _InfoRow(
                  label: strings.hwFieldModel,
                  value: [
                    m.modelName,
                    m.name,
                    if (m.primary) strings.primaryTag,
                  ].where((s) => s.isNotEmpty).join(' · '),
                ),
                _InfoRow(
                  label: strings.hwFieldResolution,
                  value: m.widthPx > 0 && m.heightPx > 0
                      ? '${m.widthPx} × ${m.heightPx}'
                      : '',
                ),
              ]),
        ],
      ));
    }

    final osRows = [
      if (hw.machineModel.isNotEmpty)
        _InfoRow(label: strings.hwFieldModel, value: hw.machineModel),
      _InfoRow(label: strings.hwFieldModel, value: hw.osCaption),
      _InfoRow(label: strings.hwFieldArch, value: hw.osArchitecture),
      _InfoRow(label: strings.hwFieldKernel, value: hw.kernelVersion),
    ];
    groups.add(_group(context, strings.hwSystem, rows: osRows));

    return GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: groups,
      ),
    );
  }

  Widget _group(
    BuildContext context,
    String title, {
    required List<_InfoRow> rows,
  }) {
    final visible = rows.where((r) => r.isVisible).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 6),
          ...visible.map((r) => r.toWidget(context)),
        ],
      ),
    );
  }

  String? _cpuCores(CpuSpec cpu) {
    final parts = <String>[
      if (cpu.physicalCores != null) '${cpu.physicalCores}',
      if (cpu.logicalThreads != null) '${cpu.logicalThreads}',
    ];
    return parts.isEmpty ? null : parts.join(' / ');
  }

  String? _clock(int? mhz) {
    if (mhz == null || mhz <= 0) return null;
    return '${(mhz / 1000).toStringAsFixed(2)} GHz';
  }

  String _kindLabel(String kind) => switch (kind) {
        'wifi' => strings.hwKindWifi,
        'ethernet' => strings.hwKindEthernet,
        _ => '',
      };

  String _netState(bool? connected, AppStringsDictionary dict) {
    if (connected == null) return '';
    return connected ? dict.netOnline : dict.netOffline;
  }

  String? _netSpeed(int? bps) {
    if (bps == null || bps <= 0) return null;
    if (bps >= 1000000000) return '${(bps / 1e9).toStringAsFixed(1)} Gbps';
    if (bps >= 1000000) return '${(bps / 1e6).toStringAsFixed(0)} Mbps';
    return '${(bps / 1e3).toStringAsFixed(0)} kbps';
  }
}

/// 单条键值行：标签左对齐次要色，值右侧；值为空时不可见。
class _InfoRow {
  final String label;
  final String? value;

  const _InfoRow({required this.label, required this.value});

  bool get isVisible => value != null && value!.isNotEmpty;

  Widget toWidget(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 88,
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: DSTheme.textSecondary)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      );
}
