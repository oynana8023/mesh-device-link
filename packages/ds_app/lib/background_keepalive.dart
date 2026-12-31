import 'package:flutter/services.dart';

/// 后台连接常驻原生后端（Android 前台服务）。
///
/// 桌面端没有这个语义：Windows 进程不会因为切窗口被回收，所以本类在桌面上
/// 一律回 `false`（表示「不需要 / 不可用」），由调用方决定是否显示开关。
class BackgroundKeepAlive {
  static const MethodChannel _channel = MethodChannel('com.devicemesh/control');

  bool _active = false;

  /// 本机是否已开启常驻（以原生回执为准，不靠本地猜测）。
  bool get active => _active;

  /// 开启常驻：成功返回 true。桥接缺失 / 平台不支持时返回 false，不抛异常。
  Future<bool> start() async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'startSessionKeepAlive',
      );
      _active = result?['success'] == true;
      return _active;
    } on MissingPluginException {
      _active = false;
      return false;
    } on PlatformException {
      _active = false;
      return false;
    } catch (_) {
      // 单元测试等未初始化 binding 的环境下取不到 messenger；
      // 静默回落「未开启」，不影响仓库其余逻辑。
      _active = false;
      return false;
    }
  }

  /// 查询本机是否已在「不受电池优化限制」白名单内；桌面 / 旧系统返回 null（无此机制）。
  Future<bool?> ignoringBatteryOptimizations() async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'batteryOptimizationStatus',
      );
      final ignoring = result?['ignoring'];
      if (ignoring is bool) return ignoring;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 拉起系统授权页，请用户允许本应用后台不受限。
  /// 返回是否成功拉起（用户是否真的允许要以 [ignoringBatteryOptimizations] 复查）。
  Future<bool> requestIgnoreBatteryOptimizations() async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'requestIgnoreBatteryOptimizations',
      );
      return result?['success'] == true;
    } catch (_) {
      return false;
    }
  }

  /// 关闭常驻；重复调用安全。
  Future<void> stop() async {
    _active = false;
    try {
      await _channel.invokeMethod<Object?>('stopSessionKeepAlive');
    } on MissingPluginException {
      // 桌面端未注册，忽略。
    } on PlatformException {
      // 原生拒绝（个别 ROM 权限策略），忽略：服务侧已是最好状态。
    } catch (_) {
      // binding 未初始化等环境，忽略。
    }
  }
}
