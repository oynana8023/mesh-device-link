/// 静态硬件信息（整机规格快照）。
///
/// 对照图吧工具箱 / AIDA64 一类硬件检测工具的维度，把 CPU、主板、内存、
/// 显卡、磁盘、网卡、声卡等静态规格结构化。被控端侧车采集不到的部分为
/// null；列表默认空，禁止用估算值或占位读数伪装真实硬件信息。
library;

import 'enum_decode.dart';

/// CPU 规格。
class CpuSpec {
  /// 型号全名，如 `Intel(R) Xeon(R) E3-1241 v3 @ 3.50GHz`。
  final String modelName;

  /// 物理核心数；未知为 null。
  final int? physicalCores;

  /// 逻辑线程数；未知为 null。
  final int? logicalThreads;

  /// 标称最大主频（MHz）；未知为 null。
  final int? maxClockMhz;

  /// 指令集架构，如 `x86_64` / `arm64`；未知为空串。
  final String architecture;

  const CpuSpec({
    this.modelName = '',
    this.physicalCores,
    this.logicalThreads,
    this.maxClockMhz,
    this.architecture = '',
  });

  Map<String, dynamic> toJson() => {
        'modelName': modelName,
        'physicalCores': physicalCores,
        'logicalThreads': logicalThreads,
        'maxClockMhz': maxClockMhz,
        'architecture': architecture,
      };

  factory CpuSpec.fromJson(Map<String, dynamic> json) => CpuSpec(
        modelName: asStringOrEmpty(json['modelName']),
        physicalCores: asNullableNonNegativeInt(json['physicalCores']),
        logicalThreads: asNullableNonNegativeInt(json['logicalThreads']),
        maxClockMhz: asNullableNonNegativeInt(json['maxClockMhz']),
        architecture: asStringOrEmpty(json['architecture']),
      );
}

/// 主板 / BIOS 规格。
class BoardSpec {
  /// 主板厂商。
  final String manufacturer;

  /// 主板型号 / 产品名。
  final String product;

  /// 主板版本。
  final String version;

  /// BIOS 版本。
  final String biosVersion;

  const BoardSpec({
    this.manufacturer = '',
    this.product = '',
    this.version = '',
    this.biosVersion = '',
  });

  Map<String, dynamic> toJson() => {
        'manufacturer': manufacturer,
        'product': product,
        'version': version,
        'biosVersion': biosVersion,
      };

  factory BoardSpec.fromJson(Map<String, dynamic> json) => BoardSpec(
        manufacturer: asStringOrEmpty(json['manufacturer']),
        product: asStringOrEmpty(json['product']),
        version: asStringOrEmpty(json['version']),
        biosVersion: asStringOrEmpty(json['biosVersion']),
      );
}

/// 单条物理内存条。
class MemoryModuleSpec {
  /// 单条容量（字节）；未知为 null。
  final int? capacityBytes;

  /// 标称频率（MHz）；未知为 null。
  final int? speedMhz;

  /// 厂商。
  final String manufacturer;

  /// 部件号（PartNumber）。
  final String partNumber;

  /// 插槽位置（DeviceLocator）。
  final String slot;

  /// SMBIOS 内存类型编码（`Win32_PhysicalMemory.SMBIOSMemoryType`）；
  /// 未知为 null。可读名称见 [memoryTypeName]。
  final int? memoryTypeCode;

  const MemoryModuleSpec({
    this.capacityBytes,
    this.speedMhz,
    this.manufacturer = '',
    this.partNumber = '',
    this.slot = '',
    this.memoryTypeCode,
  });

  Map<String, dynamic> toJson() => {
        'capacityBytes': capacityBytes,
        'speedMhz': speedMhz,
        'manufacturer': manufacturer,
        'partNumber': partNumber,
        'slot': slot,
        'memoryTypeCode': memoryTypeCode,
      };

  factory MemoryModuleSpec.fromJson(Map<String, dynamic> json) =>
      MemoryModuleSpec(
        capacityBytes: asNullableNonNegativeInt(json['capacityBytes']),
        speedMhz: asNullableNonNegativeInt(json['speedMhz']),
        manufacturer: asStringOrEmpty(json['manufacturer']),
        partNumber: asStringOrEmpty(json['partNumber']),
        slot: asStringOrEmpty(json['slot']),
        memoryTypeCode: asNullableNonNegativeInt(json['memoryTypeCode']),
      );
}

/// SMBIOS 内存类型编码 → 可读名称。
///
/// 仅映射消费机常见类型；识别不出返回空串，不猜测。编码口径见
/// Win32_PhysicalMemory.SMBIOSMemoryType。
String memoryTypeName(int? code) => switch (code) {
      16 => 'DDR',
      21 => 'DDR2',
      24 => 'DDR3',
      26 => 'DDR4',
      28 => 'LPDDR3',
      29 => 'LPDDR4',
      34 => 'DDR5',
      _ => '',
    };

/// 内存规格。
class MemorySpec {
  /// 物理内存总量（字节）；未知为 null。
  final int? totalBytes;

  /// 内存条明细；枚举不到时为空列表。
  final List<MemoryModuleSpec> modules;

  const MemorySpec({
    this.totalBytes,
    this.modules = const [],
  });

  Map<String, dynamic> toJson() => {
        'totalBytes': totalBytes,
        'modules': modules.map((m) => m.toJson()).toList(),
      };

  factory MemorySpec.fromJson(Map<String, dynamic> json) => MemorySpec(
        totalBytes: asNullableNonNegativeInt(json['totalBytes']),
        modules: decodeList(
          json['modules'],
          (e) => MemoryModuleSpec.fromJson(e.cast<String, dynamic>()),
        ),
      );
}

/// 显卡规格。
class GpuSpec {
  /// 显卡型号名。
  final String name;

  /// 板载显存（MB）；未知为 null。
  final int? adapterMemoryMb;

  /// 驱动版本。
  final String driverVersion;

  /// 厂商，如 NVIDIA / AMD / Intel；未知为空串。
  final String vendor;

  const GpuSpec({
    this.name = '',
    this.adapterMemoryMb,
    this.driverVersion = '',
    this.vendor = '',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'adapterMemoryMb': adapterMemoryMb,
        'driverVersion': driverVersion,
        'vendor': vendor,
      };

  factory GpuSpec.fromJson(Map<String, dynamic> json) => GpuSpec(
        name: asStringOrEmpty(json['name']),
        adapterMemoryMb: asNullableNonNegativeInt(json['adapterMemoryMb']),
        driverVersion: asStringOrEmpty(json['driverVersion']),
        vendor: asStringOrEmpty(json['vendor']),
      );
}

/// 磁盘规格。
class DiskSpec {
  /// 磁盘型号 / 产品名。
  final String model;

  /// 容量（字节）；未知为 null。
  final int? capacityBytes;

  /// 接口类型，如 NVMe / SATA / eMMC；未知为空串。
  final String interfaceType;

  /// 健康状态文本；未知为空串。
  final String health;

  const DiskSpec({
    this.model = '',
    this.capacityBytes,
    this.interfaceType = '',
    this.health = '',
  });

  Map<String, dynamic> toJson() => {
        'model': model,
        'capacityBytes': capacityBytes,
        'interfaceType': interfaceType,
        'health': health,
      };

  factory DiskSpec.fromJson(Map<String, dynamic> json) => DiskSpec(
        model: asStringOrEmpty(json['model']),
        capacityBytes: asNullableNonNegativeInt(json['capacityBytes']),
        interfaceType: asStringOrEmpty(json['interfaceType']),
        health: asStringOrEmpty(json['health']),
      );
}

/// 网卡规格。
class NetworkAdapterSpec {
  /// 网卡名称 / 描述。
  final String name;

  /// MAC 地址。
  final String macAddress;

  /// 链路类型：`wifi` / `ethernet` / 未知 `unknown`。
  final String kind;

  /// 链路速率（bps）；未知或未连接为 null。
  final int? speedBps;

  /// 是否已连接到网络；未知为 null。
  final bool? connected;

  const NetworkAdapterSpec({
    this.name = '',
    this.macAddress = '',
    this.kind = 'unknown',
    this.speedBps,
    this.connected,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'macAddress': macAddress,
        'kind': kind,
        'speedBps': speedBps,
        'connected': connected,
      };

  factory NetworkAdapterSpec.fromJson(Map<String, dynamic> json) =>
      NetworkAdapterSpec(
        name: asStringOrEmpty(json['name']),
        macAddress: asStringOrEmpty(json['macAddress']),
        kind: asStringOrEmpty(json['kind']).isEmpty
            ? 'unknown'
            : asStringOrEmpty(json['kind']),
        speedBps: asNullableNonNegativeInt(json['speedBps']),
        connected: asNullableBool(json['connected']),
      );
}

/// 声卡规格。
class AudioAdapterSpec {
  /// 声卡名称 / 描述。
  final String name;

  const AudioAdapterSpec({this.name = ''});

  Map<String, dynamic> toJson() => {'name': name};

  factory AudioAdapterSpec.fromJson(Map<String, dynamic> json) =>
      AudioAdapterSpec(name: asStringOrEmpty(json['name']));
}

/// 显示器规格（整机快照里的屏幕枚举，对照图吧工具箱“显示器”一项）。
class MonitorSpec {
  /// EDID 产品名 / 型号，如 `H15F8[SKG1502]`；未知为空串。
  final String modelName;

  /// 设备名 / 备注，取不到型号时作为兜底显示。
  final String name;

  /// 当前分辨率宽（像素）；未知为 0。
  final int widthPx;

  /// 当前分辨率高（像素）；未知为 0。
  final int heightPx;

  /// 是否为主显示器。
  final bool primary;

  const MonitorSpec({
    this.modelName = '',
    this.name = '',
    this.widthPx = 0,
    this.heightPx = 0,
    this.primary = false,
  });

  Map<String, dynamic> toJson() => {
        'modelName': modelName,
        'name': name,
        'widthPx': widthPx,
        'heightPx': heightPx,
        'primary': primary,
      };

  factory MonitorSpec.fromJson(Map<String, dynamic> json) => MonitorSpec(
        modelName: asStringOrEmpty(json['modelName']),
        name: asStringOrEmpty(json['name']),
        widthPx: asNonNegativeInt(json['widthPx'], 0),
        heightPx: asNonNegativeInt(json['heightPx'], 0),
        primary: asBoolOr(json['primary'], false),
      );
}

/// 静态硬件信息快照。
///
/// 各部分采集不到时为 null；列表默认空。整个快照无任何可读信息时
/// [isEmpty] 为 true，UI 应显示“本机硬件信息待采集”而不是空骨架。
class HardwareInfo {
  final CpuSpec? cpu;
  final BoardSpec? board;
  final MemorySpec? memory;
  final List<GpuSpec> gpus;
  final List<DiskSpec> disks;
  final List<NetworkAdapterSpec> networks;
  final List<AudioAdapterSpec> audio;
  final List<MonitorSpec> monitors;

  /// 操作系统名称，如 `Windows 10 Pro for Workstations 22H2 64 位`。
  final String osCaption;

  /// 整机型号（`Win32_ComputerSystem.Model`），如品牌机机型；未知为空串。
  final String machineModel;

  /// 操作系统架构，如 `64-bit`；未知为空串。
  final String osArchitecture;

  /// 内核 / 固件版本；未知为空串。
  final String kernelVersion;

  const HardwareInfo({
    this.cpu,
    this.board,
    this.memory,
    this.gpus = const [],
    this.disks = const [],
    this.networks = const [],
    this.audio = const [],
    this.monitors = const [],
    this.osCaption = '',
    this.machineModel = '',
    this.osArchitecture = '',
    this.kernelVersion = '',
  });

  /// 是否没有任何可读硬件信息。
  bool get isEmpty =>
      cpu == null &&
      board == null &&
      memory == null &&
      gpus.isEmpty &&
      disks.isEmpty &&
      networks.isEmpty &&
      audio.isEmpty &&
      monitors.isEmpty &&
      osCaption.isEmpty &&
      machineModel.isEmpty &&
      osArchitecture.isEmpty &&
      kernelVersion.isEmpty;

  Map<String, dynamic> toJson() => {
        'cpu': cpu?.toJson(),
        'board': board?.toJson(),
        'memory': memory?.toJson(),
        'gpus': gpus.map((g) => g.toJson()).toList(),
        'disks': disks.map((d) => d.toJson()).toList(),
        'networks': networks.map((n) => n.toJson()).toList(),
        'audio': audio.map((a) => a.toJson()).toList(),
        'monitors': monitors.map((m) => m.toJson()).toList(),
        'osCaption': osCaption,
        'machineModel': machineModel,
        'osArchitecture': osArchitecture,
        'kernelVersion': kernelVersion,
      };

  factory HardwareInfo.fromJson(Map<String, dynamic> json) => HardwareInfo(
        cpu: json['cpu'] is Map
            ? CpuSpec.fromJson((json['cpu'] as Map).cast<String, dynamic>())
            : null,
        board: json['board'] is Map
            ? BoardSpec.fromJson((json['board'] as Map).cast<String, dynamic>())
            : null,
        memory: json['memory'] is Map
            ? MemorySpec.fromJson(
                (json['memory'] as Map).cast<String, dynamic>())
            : null,
        gpus: decodeList(
          json['gpus'],
          (e) => GpuSpec.fromJson(e.cast<String, dynamic>()),
        ),
        disks: decodeList(
          json['disks'],
          (e) => DiskSpec.fromJson(e.cast<String, dynamic>()),
        ),
        networks: decodeList(
          json['networks'],
          (e) => NetworkAdapterSpec.fromJson(e.cast<String, dynamic>()),
        ),
        audio: decodeList(
          json['audio'],
          (e) => AudioAdapterSpec.fromJson(e.cast<String, dynamic>()),
        ),
        monitors: decodeList(
          json['monitors'],
          (e) => MonitorSpec.fromJson(e.cast<String, dynamic>()),
        ),
        osCaption: asStringOrEmpty(json['osCaption']),
        machineModel: asStringOrEmpty(json['machineModel']),
        osArchitecture: asStringOrEmpty(json['osArchitecture']),
        kernelVersion: asStringOrEmpty(json['kernelVersion']),
      );
}

/// 列表解码：值为 List 且元素为 Map 时逐项映射，否则返回空列表。
List<T> decodeList<T>(Object? value, T Function(Map<String, dynamic>) map) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map((e) => map(e.cast<String, dynamic>()))
      .toList(growable: false);
}
