package com.devicemesh.mobile

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.TrafficStats
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Environment
import android.os.StatFs
import android.media.AudioManager
import android.media.RingtoneManager
import android.view.KeyEvent
import android.hardware.camera2.CameraManager
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.FileReader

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

  /// 上一次 /proc/stat 采样基线，用于计算两次之间的 CPU 占用。
  private var lastCpuTotal: Long = 0
  private var lastCpuIdle: Long = 0

  /// 上一次 TrafficStats 累计基线，用于计算网络速率。
  private var lastRxBytes: Long = 0
  private var lastTxBytes: Long = 0
  private var lastNetAt: Long = 0

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
    acquireMulticastLock()
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        // 采集：电池 / 内存 / CPU / 存储 / 网络 / 进程概览
        "getTelemetry" -> result.success(telemetry())

        // 采集：已连接蓝牙设备枚举
        "getBluetooth" -> result.success(bluetoothDevices())

        // 被控：统一命令分发（音量 / 亮度 / 闪光灯 / 响铃 / 媒体键等）
        "executeCommand" -> {
          val command = call.argument<String>("command")
          val args = call.argument<Map<String, Any?>>("args") ?: emptyMap()
          result.success(executeCommand(command, args))
        }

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

  /// 读取 /proc/stat 首行，返回 (总 jiffies, idle+jiffies)；不可读返回 null。
  private fun readCpuSnapshot(): Pair<Long, Long>? {
    return try {
      BufferedReader(FileReader("/proc/stat")).use { br ->
        val line = br.readLine() ?: return null
        val parts = line.split(Regex("\\s+")).drop(1)
        if (parts.size < 5) return null
        val nums = parts.map { it.toLongOrNull() ?: 0L }
        val total = nums.sum()
        val idle = nums[3] + nums[4]
        total to idle
      }
    } catch (_: Exception) {
      null
    }
  }

  /// 两次采样间的 CPU 占用百分比；首次调用无基线返回 null。
  private fun cpuUsagePercent(): Double? {
    val (total, idle) = readCpuSnapshot() ?: return null
    if (lastCpuTotal == 0L) {
      lastCpuTotal = total
      lastCpuIdle = idle
      return null
    }
    val totalDelta = total - lastCpuTotal
    val idleDelta = idle - lastCpuIdle
    lastCpuTotal = total
    lastCpuIdle = idle
    if (totalDelta <= 0) return null
    val usage = 100.0 * (1.0 - idleDelta.toDouble() / totalDelta.toDouble())
    usage.coerceIn(0.0, 100.0)
  }

  /// 当前 CPU 频率（MHz）；节点不可读返回 null。
  private fun cpuFrequencyMhz(): Double? {
    return try {
      val freqKhz = File("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq")
        .readText().trim().toLongOrNull() ?: return null
      freqKhz / 1000.0
    } catch (_: Exception) {
      null
    }
  }

  /// 存储 (总容量 GB, 可用 GB)。
  private fun storageStats(): Pair<Double, Double> {
    val stat = StatFs(Environment.getDataDirectory())
    val totalBytes = stat.blockSizeLong * stat.blockCountLong
    val availBytes = stat.blockSizeLong * stat.availableBlocksLong
    return totalBytes / 1e9 to availBytes / 1e9
  }

  /// 网络 (下行 KB/s, 上行 KB/s)；首次采样无基线返回 0。
  private fun networkRates(): Pair<Double, Double> {
    val rx = TrafficStats.getTotalRxBytes()
    val tx = TrafficStats.getTotalTxBytes()
    val now = System.currentTimeMillis()
    if (lastRxBytes == 0L) {
      lastRxBytes = rx
      lastTxBytes = tx
      lastNetAt = now
      return 0.0 to 0.0
    }
    val deltaSec = (now - lastNetAt) / 1000.0
    val downKb = if (deltaSec > 0) ((rx - lastRxBytes) / 1024.0) / deltaSec else 0.0
    val upKb = if (deltaSec > 0) ((tx - lastTxBytes) / 1024.0) / deltaSec else 0.0
    lastRxBytes = rx
    lastTxBytes = tx
    lastNetAt = now
    return downKb.coerceAtLeast(0.0) to upKb.coerceAtLeast(0.0)
  }

  /// 枚举已连接的蓝牙设备；缺少 BLUETOOTH_CONNECT 或无连接时返回空列表。
  private fun bluetoothDevices(): List<Map<String, Any?>> {
    val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
      ?: return emptyList()
    val adapter = manager.adapter ?: return emptyList()
    val profiles = listOf(
      BluetoothProfile.HEADSET,
      BluetoothProfile.A2DP,
      BluetoothProfile.GATT,
    )
    // address → (device, 连接的首个 profile)；不同 profile 重复出现时保留首条。
    val connected = LinkedHashMap<String, Pair<BluetoothDevice, Int>>()
    for (profile in profiles) {
      try {
        val devices = adapter.getConnectedDevices(profile)
        for (device in devices) {
          connected.putIfAbsent(device.address, device to profile)
        }
      } catch (_: Exception) {
        // 权限缺失 / 该 profile 无设备：跳过，不抛异常。
      }
    }
    return connected.values.map { (device, profile) ->
      val kind = when (profile) {
        BluetoothProfile.HEADSET -> "headset"
        BluetoothProfile.A2DP -> "speaker"
        else -> "other"
      }
      mapOf(
        "name" to (device.name ?: "未命名设备"),
        "address" to device.address,
        "kind" to kind,
        "connected" to true,
      )
    }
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

    val rawProcesses = am.runningAppProcesses ?: emptyList()
    val pids = rawProcesses.map { it.pid }.toIntArray()
    val memInfos = am.getProcessMemoryInfo(pids)
    val processes = rawProcesses.mapIndexed { index, info ->
      val pssMb = memInfos.getOrNull(index)?.pss?.let { it / 1024.0 } ?: 0.0
      mapOf(
        "name" to info.processName,
        "pid" to info.pid,
        "foreground" to (info.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND),
        "memoryMb" to pssMb,
      )
    }

    val (storageTotal, storageAvail) = storageStats()
    val (netDown, netUp) = networkRates()

    return mapOf(
      "battery.level" to batteryPct,
      "battery.temperature" to if (temp >= 0) temp / 10.0 else null,
      "memory.total" to memoryInfo.totalMem,
      "memory.available" to memoryInfo.availMem,
      "cpu.usage" to cpuUsagePercent(),
      "cpu.frequency" to cpuFrequencyMhz(),
      "storage.total" to storageTotal,
      "storage.used" to (storageTotal - storageAvail),
      "network.down" to netDown,
      "network.up" to netUp,
      "processes" to processes,
    )
  }

  private fun ok(message: String) = mapOf(
    "success" to true,
    "errorCode" to null,
    "message" to message,
  )

  private fun failed(errorCode: String, message: String) = mapOf(
    "success" to false,
    "errorCode" to errorCode,
    "message" to message,
  )

  private fun unsupported(message: String) = failed("unsupported", message)

  /// 统一命令分发：能在 Android 落地的命令映射到系统 API；未落地的回执 unsupported。
  /// 锁屏 / 注销 / 重启等受系统权限与二次确认约束，不在普通应用内强制执行。
  private fun executeCommand(
    command: String?,
    args: Map<String, Any?>,
  ): Map<String, Any?> {
    if (command == null) return failed("invalid-arg", "命令为空")
    return when (command) {
      "volumeSet" -> {
        val volume = (args["volume"] as? Number)?.toInt()
          ?: return failed("invalid-arg", "缺少 volume")
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val target = volume.coerceIn(0, 100)
        val index = (target / 100.0 * max).toInt().coerceIn(0, max)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
        ok("音量已调整")
      }
      "displayBrightnessSet" -> {
        val brightness = (args["brightness"] as? Number)?.toDouble()
          ?: return failed("invalid-arg", "缺少 brightness")
        val attrs = window.attributes
        attrs.screenBrightness = brightness.coerceIn(0.0, 1.0)
        window.attributes = attrs
        ok("亮度已调整")
      }
      "flashlightToggle" -> {
        val on = args["on"] as? Boolean ?: true
        if (setTorch(on)) ok("闪光灯已${if (on) "开启" else "关闭"}")
        else failed("failed", "闪光灯不可用（相机被占用或缺少权限）")
      }
      "ringPhone" -> ringPhone()
      "mediaNext", "mediaPrevious", "mediaPlayPause", "mediaStop", "mediaMuteToggle" -> {
        dispatchMediaKey(command)
        ok("媒体键已发送")
      }
      else -> unsupported("命令 $command 暂未在 Android 落地")
    }
  }

  /// 向当前媒体会话发送媒体按键。
  private fun dispatchMediaKey(action: String) {
    val code = when (action) {
      "mediaNext" -> KeyEvent.KEYCODE_MEDIA_NEXT
      "mediaPrevious" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
      "mediaPlayPause" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
      "mediaStop" -> KeyEvent.KEYCODE_MEDIA_STOP
      "mediaMuteToggle" -> KeyEvent.KEYCODE_VOLUME_MUTE
      else -> return
    }
    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
    audio.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
  }

  /// 开关手电筒；相机不可用或缺少相机权限时返回 false。
  private fun setTorch(on: Boolean): Boolean {
    return try {
      val cameraManager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
      val cameraId = cameraManager.cameraIdList.firstOrNull() ?: return false
      cameraManager.setTorchMode(cameraId, on)
      true
    } catch (_: Exception) {
      false
    }
  }

  /// 播放默认铃音便于寻找手机；振动需 VIBRATE 权限，待权限补充后接入。
  private fun ringPhone(): Map<String, Any?> {
    return try {
      val ringtone = RingtoneManager.getRingtone(
        this,
        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
      )
      ringtone?.play()
      ok("已响铃")
    } catch (_: Exception) {
      failed("failed", "响铃失败")
    }
  }
}
