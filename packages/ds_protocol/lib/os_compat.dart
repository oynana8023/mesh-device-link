/// 跨平台 / 跨版本兼容识别纯函数。
///
/// 这些函数不调用原生 API，仅根据侧车已采集到的型号名 / 内部 BuildNumber
/// 做归类，便于诊断日志与硬件卡片标注环境；识别不出时返回空串，不猜测填充。
library os_compat;

/// 根据 Windows 内部 BuildNumber 推断营销版本名。
///
/// 注意：Win8.1 起 `GetVersionEx` 在未加清单时会回退成 6.2，因此版本识别以
/// WMI `Win32_OperatingSystem.BuildNumber` 为准，而不是内核版本号。
/// 识别不出（XP 及更早、或内部编号缺失）时返回空串。
///
/// 主要分界（参考 Microsoft 发布健康文档）：
/// - 7600/7601  Windows 7
/// - 9200       Windows 8
/// - 9600       Windows 8.1
/// - 10240–21999 Windows 10（含 1507–22H2）
/// - >=22000    Windows 11（22000/22621/26100 等）
String windowsMarketingName(int? build) {
  if (build == null) return '';
  if (build >= 22000) return 'Windows 11';
  if (build >= 10240) return 'Windows 10';
  if (build >= 9600) return 'Windows 8.1';
  if (build >= 9200) return 'Windows 8';
  if (build >= 7600) return 'Windows 7';
  return '';
}

/// 从 CPU 型号全名提取厂商标识；识别不出返回空串。
///
/// 型号名样例：`Intel(R) Xeon(R) E3-1241 v3 @ 3.50GHz`、
/// `AMD Ryzen 5 5600X 6-Core Processor`。
String cpuVendorFromModel(String modelName) {
  final m = modelName.toLowerCase();
  if (m.contains('intel')) return 'Intel';
  if (m.contains('amd')) return 'AMD';
  if (m.contains('qualcomm')) return 'Qualcomm';
  if (m.contains('snapdragon')) return 'Qualcomm';
  if (m.contains('apple')) return 'Apple';
  if (m.contains('arm')) return 'ARM';
  return '';
}

/// 从显卡型号名提取厂商标识；识别不出返回空串。
///
/// 型号名样例：`NVIDIA GeForce RTX 3060`、`Radeon RX 580`、
/// `Intel(R) UHD Graphics 730`、`Qualcomm Adreno 730`。
String gpuVendorFromModel(String gpuName) {
  final m = gpuName.toLowerCase();
  if (m.contains('nvidia') ||
      m.contains('geforce') ||
      m.contains('ge force') ||
      m.contains('rtx') ||
      m.contains('gtx')) {
    return 'NVIDIA';
  }
  if (m.contains('amd') || m.contains('radeon') || m.contains('vega')) {
    return 'AMD';
  }
  if (m.contains('intel') ||
      m.contains('uhd') ||
      m.contains('iris') ||
      m.contains(' hd graphics')) {
    return 'Intel';
  }
  if (m.contains('qualcomm') || m.contains('adreno')) return 'Qualcomm';
  if (m.contains('mali')) return 'ARM';
  return '';
}
