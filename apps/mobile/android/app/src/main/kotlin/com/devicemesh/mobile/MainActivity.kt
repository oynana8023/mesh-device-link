package com.devicemesh.mobile

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.BatteryManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// DeviceMesh Android 原生通道骨架。
///
/// Dart 侧经 [CHANNEL] 调用方法；方法名与协议命令一一对应。
/// 标注“真机验收”的能力需在对应机型上核对权限、后台限制与厂商 ROM 差异。
class MainActivity : FlutterActivity() {

  companion object {
    const val CHANNEL = "com.devicemesh/control"
  }

  private lateinit var channel: MethodChannel

  /// 局域网广播 / 组播接收锁：Android 默认会限制组播包投递，
  /// 持有锁后才能稳定收到同网段 UDP 宣告包。
  private var multicastLock: WifiManager.MulticastLock? = null

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
    acquireMulticastLock()
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        // 采集：电池 / 内存 / 进程概览
        "getTelemetry" -> result.success(telemetry())

        // 控制：音量 / 亮度
        "setVolume" -> {
          val volume = call.argument<Number>("volume")?.toInt()
          // TODO(真机验收): AudioManager.setStreamVolume(STREAM_MUSIC, volume, 0)
          result.success(volume != null)
        }
        "setBrightness" -> {
          val brightness = call.argument<Number>("brightness")?.toInt()
          // TODO(真机验收): window.attributes = brightness 0..255
          result.success(brightness != null)
        }

        // 被控：闪光灯 / 找手机 / 拍照
        "setFlashlight" -> {
          val on = call.argument<Boolean>("on") ?: false
          // TODO(真机验收): Camera2CameraControl.setTorchMode(on)
          result.success(on)
        }
        "ringPhone" -> {
          // TODO(真机验收): 触发响铃 + 振动，后台触发受系统限制
          result.success(true)
        }
        "capturePhoto" -> {
          // TODO(真机验收): CameraX ImageCapture 拍照，回传图片路径
          result.success(null)
        }

        // 外设复用：作为摄像头 / 麦克风 / 喇叭 / 收音机提供给对端
        "peripheralStart", "peripheralStop" -> {
          val role = call.argument<String>("role")
          // TODO(真机验收): 建立对应媒体采集/播放会话，经通道回传
          result.success(role != null)
        }

        // 媒体控制：播放/暂停/切歌/静音
        "mediaKey" -> {
          val action = call.argument<String>("action")
          // TODO(真机验收): 向系统 MediaSession 发送媒体按键
          result.success(action != null)
        }

        // 会话控制：锁屏 / 注销（架构禁用远程关机）
        "lockSystem" -> {
          // TODO(真机验收): 设备策略锁屏；注销需二次确认
          result.success(true)
        }
        "logoffSystem" -> {
          // TODO(真机验收): 注销当前用户，需被控端二次确认
          result.success(false)
        }

        // 输入与快捷动作：组合键 / 自定义动作 / 定时动作
        "sendShortcut" -> {
          val chord = call.argument<Map<String, Any?>>("chord")
          // TODO(真机验收): 注入组合键（Ctrl/Alt/Shift/Meta + 主键）
          result.success(chord != null)
        }
        "runQuickAction" -> {
          val target = call.argument<String>("target")
          // TODO(真机验收): 启动应用 / 打开网址 / 执行白名单脚本
          result.success(target != null)
        }

        // 多显示器切换
        "switchDisplay" -> {
          val displayId = call.argument<String>("displayId")
          // TODO(真机验收): 枚举显示器并切换主屏
          result.success(displayId != null)
        }

        // 卸载：调起系统卸载流程（移除应用本体与本机配置）
        "uninstallApp" -> {
          val intent = Intent(
            Intent.ACTION_DELETE,
            Uri.parse("package:$packageName")
          )
          startActivity(intent)
          result.success(true)
        }

        else -> result.notImplemented()
      }
    }
  }

  /// 申请组播锁：非引用计数模式，重复持锁不会叠加；onDestroy 统一释放。
  private fun acquireMulticastLock() {
    if (multicastLock?.isHeld == true) return
    val wifi = getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
    multicastLock = wifi.createMulticastLock("devicemesh-lan-discovery").apply {
      setReferenceCounted(false)
      acquire()
    }
  }

  private fun releaseMulticastLock() {
    multicastLock?.let { if (it.isHeld) it.release() }
    multicastLock = null
  }

  override fun onResume() {
    super.onResume()
    acquireMulticastLock()
  }

  override fun onPause() {
    releaseMulticastLock()
    super.onPause()
  }

  override fun onDestroy() {
    releaseMulticastLock()
    super.onDestroy()
  }

  /// 采集本机遥测快照（读不到的字段返回 null，不编造读数）。
  private fun telemetry(): Map<String, Any?> {
    val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
    val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
    val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
    val temp = battery?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
    val batteryPct = if (level >= 0 && scale > 0) level * 100.0 / scale else null

    val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    val memoryInfo = ActivityManager.MemoryInfo()
    am.getMemoryInfo(memoryInfo)

    val processes = am.runningAppProcesses?.map {
      mapOf(
        "name" to it.processName,
        "pid" to it.pid,
        "foreground" to (it.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND),
      )
    } ?: emptyList()

    return mapOf(
      "battery.level" to batteryPct,
      "battery.temperature" to if (temp >= 0) temp / 10.0 else null,
      "memory.total" to memoryInfo.totalMem,
      "memory.available" to memoryInfo.availMem,
      "processes" to processes,
    )
  }
}
