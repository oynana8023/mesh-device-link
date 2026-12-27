import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  group('HardwareInfo 模型往返', () {
    test('全量字段序列化后还原一致', () {
      const hw = HardwareInfo(
        cpu: CpuSpec(
          modelName: 'Intel(R) Xeon(R) E3-1241 v3 @ 3.50GHz',
          physicalCores: 4,
          logicalThreads: 8,
          maxClockMhz: 3500,
          architecture: 'x86_64',
        ),
        board: BoardSpec(
          manufacturer: 'Intel',
          product: 'B85',
          version: 'A1',
          biosVersion: 'H15F8',
        ),
        memory: MemorySpec(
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
        gpus: [
          GpuSpec(
            name: 'Radeon RX 580',
            adapterMemoryMb: 8192,
            driverVersion: '27.20.15021.1',
            vendor: 'AMD',
          ),
        ],
        disks: [
          DiskSpec(
            model: 'Flash War S500 Pro',
            capacityBytes: 512110190592,
            interfaceType: 'NVMe',
            health: 'OK',
          ),
        ],
        networks: [
          NetworkAdapterSpec(
            name: 'WiFi 6 802.11ax USB Adapter',
            macAddress: 'A8-44-11-22-33-44',
            kind: 'wifi',
            speedBps: 1200000000,
            connected: true,
          ),
        ],
        audio: [AudioAdapterSpec(name: 'High Definition Audio Device')],
        monitors: const [
          MonitorSpec(
            modelName: 'H15F8[SKG1502]',
            name: '默认显示器',
            widthPx: 1920,
            heightPx: 1080,
            primary: true,
          ),
        ],
        osCaption: 'Windows 10 Pro for Workstations 22H2 64 位',
        machineModel: 'B85 整机',
        osArchitecture: '64-bit',
        kernelVersion: '19045.2965',
      );

      final restored = HardwareInfo.fromJson(hw.toJson());
      expect(restored.isEmpty, false);
      expect(restored.cpu!.modelName, hw.cpu!.modelName);
      expect(restored.cpu!.physicalCores, 4);
      expect(restored.memory!.modules.single.speedMhz, 1333);
      expect(restored.memory!.totalBytes, 17179869184);
      expect(restored.gpus.single.vendor, 'AMD');
      expect(restored.gpus.single.adapterMemoryMb, 8192);
      expect(restored.disks.single.model, 'Flash War S500 Pro');
      expect(restored.networks.single.kind, 'wifi');
      expect(restored.networks.single.speedBps, 1200000000);
      expect(restored.networks.single.connected, true);
      expect(restored.audio.single.name, 'High Definition Audio Device');
      expect(restored.monitors.single.modelName, 'H15F8[SKG1502]');
      expect(restored.monitors.single.widthPx, 1920);
      expect(restored.monitors.single.primary, true);
      expect(restored.osCaption, hw.osCaption);
      expect(restored.machineModel, 'B85 整机');
      expect(restored.kernelVersion, '19045.2965');
      expect(restored.memory!.modules.single.memoryTypeCode, 24);
    });

    test('内存类型编码映射常见类型，未知回落空串', () {
      expect(memoryTypeName(24), 'DDR3');
      expect(memoryTypeName(26), 'DDR4');
      expect(memoryTypeName(34), 'DDR5');
      expect(memoryTypeName(16), 'DDR');
      expect(memoryTypeName(999), '');
      expect(memoryTypeName(null), '');
    });

    test('空 JSON 解析后 isEmpty 为 true，各部分回落空态', () {
      final hw = HardwareInfo.fromJson(const <String, dynamic>{});
      expect(hw.isEmpty, true);
      expect(hw.cpu, null);
      expect(hw.board, null);
      expect(hw.memory, null);
      expect(hw.gpus, isEmpty);
      expect(hw.disks, isEmpty);
      expect(hw.networks, isEmpty);
      expect(hw.audio, isEmpty);
      expect(hw.monitors, isEmpty);
      expect(hw.osCaption, '');
    });

    test('脏类型字段不抛异常并回落默认值', () {
      final hw = HardwareInfo.fromJson({
        'cpu': 'not-a-map',
        'board': 123,
        'memory': null,
        'gpus': 'not-a-list',
        'disks': [
          'not-a-map',
          {'model': 'Disk X', 'capacityBytes': 'oops'},
        ],
        'networks': [
          {'name': 'ETH', 'kind': ''},
        ],
        'audio': 42,
        'monitors': 'not-a-list',
        'osCaption': 999,
      });

      expect(hw.isEmpty, false);
      expect(hw.cpu, null);
      expect(hw.disks.single.model, 'Disk X');
      expect(hw.disks.single.capacityBytes, null);
      expect(hw.networks.single.kind, 'unknown');
      expect(hw.networks.single.name, 'ETH');
      expect(hw.audio, isEmpty);
      expect(hw.monitors, isEmpty);
    });

    test('子模型脏值兜底：未知数值回落 null，空字符串回落空串', () {
      final cpu = CpuSpec.fromJson({
        'modelName': 7,
        'physicalCores': 'many',
        'logicalThreads': -4,
        'architecture': null,
      });
      expect(cpu.modelName, '');
      expect(cpu.physicalCores, null);
      expect(cpu.logicalThreads, null);
      expect(cpu.architecture, '');
    });
    test('网卡链路字段脏值回落 null，不抛异常', () {
      final net = NetworkAdapterSpec.fromJson({
        'name': 'ETH',
        'kind': 'ethernet',
        'speedBps': 'many',
        'connected': 'yes',
      });
      expect(net.speedBps, null);
      expect(net.connected, null);
      expect(net.kind, 'ethernet');
    });
  });

  group('PeerDevice 硬件快照透出', () {
    test('携带 HardwareInfo 的对等会话往返后保留', () {
      final device = PeerDevice(
        deviceId: 'peer-1',
        info: DeviceInfo(
          deviceId: 'peer-1',
          displayName: '测试电脑',
          type: DeviceType.windows,
          systemVersion: '19045',
        ),
        online: true,
        permissions: PermissionSet.defaults(),
        hardware: HardwareInfo(
          cpu: CpuSpec(modelName: 'Intel Xeon E3-1241 v3', physicalCores: 4),
          osCaption: 'Windows 10 Pro',
        ),
      );

      final restored = PeerDevice.fromJson(device.toJson());
      expect(restored.hardware, isNotNull);
      expect(restored.hardware!.cpu!.modelName, 'Intel Xeon E3-1241 v3');
      expect(restored.hardware!.isEmpty, false);
    });

    test('hardware 字段为脏类型时回落 null，不抛异常', () {
      final device = PeerDevice.fromJson({
        'deviceId': 'p',
        'online': true,
        'hardware': 42,
      });
      expect(device.hardware, null);
    });
  });
}
