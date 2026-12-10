/// 蓝牙 / 外设连接条目（看板外设列表模型）。
enum BluetoothKind {
  headset,
  speaker,
  input,
  other,
  unknown,
}

class BluetoothDevice {
  /// 设备名称。
  final String name;

  /// 硬件地址（MAC）；隐私敏感场景可脱敏。
  final String address;

  /// 设备类型。
  final BluetoothKind kind;

  /// 当前是否已连接。
  final bool connected;

  /// 电量百分比（0–100），未知为 null。
  final int? batteryPercent;

  const BluetoothDevice({
    required this.name,
    required this.address,
    this.kind = BluetoothKind.unknown,
    this.connected = false,
    this.batteryPercent,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'address': address,
        'kind': kind.name,
        'connected': connected,
        'batteryPercent': batteryPercent,
      };

  factory BluetoothDevice.fromJson(Map<String, dynamic> json) =>
      BluetoothDevice(
        name: json['name'] as String? ?? '',
        address: json['address'] as String? ?? '',
        kind: BluetoothKind.values.byName(
          json['kind'] as String? ?? BluetoothKind.unknown.name,
        ),
        connected: json['connected'] as bool? ?? false,
        batteryPercent: json['batteryPercent'] as int?,
      );
}
