import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/pages/hardware_spec_card.dart';
import 'package:ds_app/l10n/app_localizations.dart';

void main() {
  const zh = Locale('zh');

  HardwareInfo buildFixture() => HardwareInfo(
        cpu: const CpuSpec(
          modelName: 'Intel Xeon E3-1241 v3',
          physicalCores: 4,
          logicalThreads: 8,
          maxClockMhz: 3500,
          architecture: 'x86_64',
        ),
        board: const BoardSpec(
          manufacturer: 'Intel',
          product: 'B85',
          version: '1.0',
          biosVersion: 'H15F8',
        ),
        memory: const MemorySpec(
          totalBytes: 17179869184,
          modules: [
            MemoryModuleSpec(
              capacityBytes: 8589934592,
              speedMhz: 1333,
              manufacturer: 'Kingston',
              partNumber: 'KHX1600',
              slot: 'DIMM 0',
              memoryTypeCode: 24,
            ),
          ],
        ),
        gpus: const [
          GpuSpec(name: 'Radeon RX 580', adapterMemoryMb: 8192, vendor: 'AMD'),
        ],
        disks: const [
          DiskSpec(
              model: 'Flash War S500 Pro',
              capacityBytes: 512110190592,
              interfaceType: 'NVMe',
              health: 'OK'),
        ],
        networks: [
          NetworkAdapterSpec(
              name: 'WiFi USB Adapter',
              macAddress: 'A8-11-22-33-44-55',
              kind: 'wifi',
              speedBps: 1000000000,
              connected: true),
        ],
        audio: const [AudioAdapterSpec(name: 'HD Audio Device')],
        monitors: const [
          MonitorSpec(
            modelName: 'H15F8[SKG1502]',
            name: '默认显示器',
            widthPx: 1920,
            heightPx: 1080,
            primary: true,
          ),
        ],
        osCaption: 'Windows 10 Pro',
        machineModel: 'B85 整机',
        osArchitecture: '64-bit',
        kernelVersion: '19045',
      );

  testWidgets('硬件快照为空时显示待采集空态', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HardwareSpecCard(
          hardware: null,
          strings: AppLocalizations(zh).strings,
        ),
      ),
    ));
    expect(find.text('硬件信息待采集'), findsOneWidget);
  });

  testWidgets('完整硬件快照按分组渲染型号 / 容量 / 线程等字段', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: HardwareSpecCard(
            hardware: buildFixture(),
            strings: AppLocalizations(zh).strings,
          ),
        ),
      ),
    ));

    expect(find.text('Intel Xeon E3-1241 v3'), findsOneWidget);
    expect(find.text('4 / 8'), findsOneWidget);
    expect(find.text('3.50 GHz'), findsOneWidget);
    expect(find.text('16.0 GB'), findsOneWidget);
    expect(find.text('Kingston · KHX1600'), findsOneWidget);
    expect(find.text('DDR3 · 8.0 GB · 1333 MHz'), findsOneWidget);
    expect(find.text('DIMM 0'), findsOneWidget);
    expect(find.text('1.0'), findsOneWidget);
    expect(find.text('Radeon RX 580 · AMD'), findsOneWidget);
    expect(find.text('8.0 GB'), findsOneWidget);
    expect(find.text('Flash War S500 Pro · NVMe'), findsOneWidget);
    expect(find.text('476.9 GB'), findsOneWidget);
    expect(find.text('WiFi USB Adapter · 无线网络 · 已连接'), findsOneWidget);
    expect(find.text('1.0 Gbps'), findsOneWidget);
    expect(find.text('H15F8[SKG1502] · 默认显示器 · 主屏'), findsOneWidget);
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(find.text('B85 整机'), findsOneWidget);
    expect(find.text('Windows 10 Pro'), findsOneWidget);
  });
}
