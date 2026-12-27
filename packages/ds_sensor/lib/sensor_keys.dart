/// 遥测指标分类。
enum SensorCategory {
  cpu,
  gpu,
  memory,
  storage,
  battery,
  display,
  audio,
  process,
  system,
}

/// 已知指标键常量与展示元数据。
///
/// 平台不支持的指标不采集；新增指标先在此登记键、单位与分类。
class SensorKey {
  final String key;
  final String label;
  final String? unit;
  final SensorCategory category;

  const SensorKey._(this.key, this.label, this.unit, this.category);

  static const cpuUsage =
      SensorKey._('cpu.usage', 'CPU 占用', '%', SensorCategory.cpu);
  static const cpuTemperature =
      SensorKey._('cpu.temperature', 'CPU 温度', '°C', SensorCategory.cpu);
  static const cpuFrequency =
      SensorKey._('cpu.frequency', 'CPU 频率', 'MHz', SensorCategory.cpu);
  static const cpuPower =
      SensorKey._('cpu.power', 'CPU 封装功耗', 'W', SensorCategory.cpu);
  static const gpuUsage =
      SensorKey._('gpu.usage', 'GPU 占用', '%', SensorCategory.gpu);
  static const gpuTemperature =
      SensorKey._('gpu.temperature', 'GPU 温度', '°C', SensorCategory.gpu);
  static const gpuMemory =
      SensorKey._('gpu.memory', '显存占用', 'MB', SensorCategory.gpu);
  static const gpuPower =
      SensorKey._('gpu.power', 'GPU 功耗', 'W', SensorCategory.gpu);
  static const memoryUsed =
      SensorKey._('memory.used', '已用内存', 'MB', SensorCategory.memory);
  static const memoryAvailable =
      SensorKey._('memory.available', '可用内存', 'MB', SensorCategory.memory);
  static const memoryCached =
      SensorKey._('memory.cached', '缓存内存', 'MB', SensorCategory.memory);
  static const memoryTemperature =
      SensorKey._('memory.temperature', '内存温度', '°C', SensorCategory.memory);
  static const storageUsed =
      SensorKey._('storage.used', '已用存储', 'GB', SensorCategory.storage);
  static const storageTotal =
      SensorKey._('storage.total', '总容量', 'GB', SensorCategory.storage);
  static const storageHealth =
      SensorKey._('storage.health', '磁盘健康度', '%', SensorCategory.storage);
  static const diskTemperature =
      SensorKey._('disk.temperature', '磁盘温度', '°C', SensorCategory.storage);
  static const motherboardTemperature =
      SensorKey._('mainboard.temperature', '主板温度', '°C', SensorCategory.system);
  static const batteryLevel =
      SensorKey._('battery.level', '电量', '%', SensorCategory.battery);
  static const batteryTemperature =
      SensorKey._('battery.temperature', '电池温度', '°C', SensorCategory.battery);
  static const batteryPower =
      SensorKey._('battery.power', '实时功耗', 'W', SensorCategory.battery);
  static const fanSpeed =
      SensorKey._('fan.speed', '风扇转速', 'rpm', SensorCategory.system);
  static const powerDraw =
      SensorKey._('power.draw', '整机功耗', 'W', SensorCategory.system);
  static const displayBrightness =
      SensorKey._('display.brightness', '亮度', '%', SensorCategory.display);
  static const audioVolume =
      SensorKey._('audio.volume', '音量', '%', SensorCategory.audio);
  static const networkUp =
      SensorKey._('network.up', '上行速率', 'KB/s', SensorCategory.system);
  static const networkDown =
      SensorKey._('network.down', '下行速率', 'KB/s', SensorCategory.system);
  static const networkConnections =
      SensorKey._('network.connections', '活跃连接数', '', SensorCategory.system);
  static const systemUptime =
      SensorKey._('system.uptime', '运行时长', 'ms', SensorCategory.system);
  static const systemLoad1m =
      SensorKey._('system.load1m', '1 分钟负载', '', SensorCategory.system);
  static const systemLoad5m =
      SensorKey._('system.load5m', '5 分钟负载', '', SensorCategory.system);
  static const fanDuty =
      SensorKey._('fan.duty', '风扇占空比', '%', SensorCategory.system);
  static const systemVoltage =
      SensorKey._('system.voltage', '电压', 'V', SensorCategory.system);
  static const systemCurrent =
      SensorKey._('system.current', '电流', 'A', SensorCategory.system);
  static const storageIoRead =
      SensorKey._('storage.ioRead', '磁盘读', 'KB/s', SensorCategory.storage);
  static const storageIoWrite =
      SensorKey._('storage.ioWrite', '磁盘写', 'KB/s', SensorCategory.storage);

  /// 全部已登记指标。
  static const List<SensorKey> all = [
    cpuUsage,
    cpuTemperature,
    cpuFrequency,
    cpuPower,
    gpuUsage,
    gpuTemperature,
    gpuMemory,
    gpuPower,
    memoryUsed,
    memoryAvailable,
    memoryCached,
    memoryTemperature,
    storageUsed,
    storageTotal,
    storageHealth,
    diskTemperature,
    motherboardTemperature,
    batteryLevel,
    batteryTemperature,
    batteryPower,
    fanSpeed,
    fanDuty,
    powerDraw,
    systemVoltage,
    systemCurrent,
    displayBrightness,
    audioVolume,
    networkUp,
    networkDown,
    networkConnections,
    systemUptime,
    systemLoad1m,
    systemLoad5m,
    storageIoRead,
    storageIoWrite,
  ];

  /// 按键查找元数据，未登记返回 null。
  static SensorKey? byKey(String key) {
    for (final k in all) {
      if (k.key == key) return k;
    }
    return null;
  }
}
