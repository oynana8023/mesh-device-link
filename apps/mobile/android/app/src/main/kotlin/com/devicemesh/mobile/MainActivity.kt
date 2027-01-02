package com.devicemesh.mobile

import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.TrafficStats
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.BatteryManager
import android.os.Build
import kotlin.math.roundToInt
import java.io.ByteArrayOutputStream
import android.os.Debug
import android.os.Environment
import android.os.HardwarePropertiesManager
import android.os.StatFs
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaCodecList
import android.media.MediaRecorder
import android.util.Log
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Looper
import android.os.PowerManager
import android.media.MediaMetadata
import android.media.RingtoneManager
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.view.KeyEvent
import android.hardware.Sensor
import android.hardware.SensorManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CaptureRequest
import android.media.Image
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.graphics.ImageFormat
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import java.nio.ByteBuffer
import java.net.NetworkInterface
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.pm.PackageManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// DeviceMesh Android 原生通道骨架。
///
/// Dart 侧经 [CHANNEL] 调用方法；方法名与协议命令一一对应。
/// 标注“真机验收”的能力需在对应机型上核对权限、后台限制与厂商 ROM 差异。
class MainActivity : FlutterActivity() {

  private lateinit var channel: MethodChannel

  /// 剪贴板变更监听器（未启用为 null）；[lastClipboardText] 用于去重，
  /// 既避免同一条内容重复推送，也避免我们写进去的内容被当成"用户刚复制"反弹。
  private var clipboardListener: ClipboardManager.OnPrimaryClipChangedListener? = null
  private var lastClipboardText: String? = null

  /// 局域网广播 / 组播接收锁：Android 默认会限制组播包投递，
  /// 持有锁后才能稳定收到同网段 UDP 宣告包。
  private var multicastLock: WifiManager.MulticastLock? = null

  /// 外置麦克风采集：AudioRecord 实例与采集线程；未采集为 null。
  private var micRecord: AudioRecord? = null
  private var micThread: Thread? = null

  /// 回声消除开关（设置页下发）：关闭后麦克风采集不再挂系统 AEC。
  private var echoCancellationEnabled = true

  /// 采集循环标志；置 false 后线程退出并释放 AudioRecord。
  @Volatile
  private var micCapturing = false

  /// 回声消除 / 降噪：设备支持就在同一个 audioSession 上开启，不支持如实回执。
  /// 这是「手机当电脑麦克风」时自己别再听到自己说话的关键一步。
  private var micEchoCanceler: android.media.audiofx.AcousticEchoCanceler? = null
  private var micNoiseSuppressor: android.media.audiofx.NoiseSuppressor? = null

  /// 指定输出端点 ID（AudioDeviceInfo.id）；-1 表示跟随系统默认输出。
  /// 新建 AudioTrack 时经 `setPreferredDevice` 生效；改选后重建轨道下一帧生效。
  @Volatile
  private var preferredOutputDeviceId = -1

  /// 扬声器回放：AudioTrack 实例；未回放为 null。首帧惰性创建。
  private var speakerTrack: AudioTrack? = null

  /// 回放轨道规格：首帧由 Dart 协商 spec 透传，缺省回落 44.1kHz / 单声道 / 16bit。
  private var speakerSpec: AudioSpecConfig = AudioSpecConfig(44100, 1, 16)

  /// 摄像头采集标志；Camera2 预览管线在本侧车接通，真机画面 / 编码待验收。
  @Volatile
  private var cameraCapturing = false

  /// Camera2 后台线程与 Handler：相机回调与帧读取均在该线程，避免阻塞主线程。
  private var cameraThread: HandlerThread? = null
  private var cameraHandler: Handler? = null
  private var cameraDevice: CameraDevice? = null
  private var cameraSession: CameraCaptureSession? = null
  private var cameraReader: ImageReader? = null

  /// 待回执的调用：openCamera / 会话配置为异步，回调内再回包，避免挂起不回包。
  private var cameraPendingResult: MethodChannel.Result? = null

  /// 副屏屏幕采集标志（MediaProjection 投影 → JPEG 帧上行）。
  @Volatile
  private var screenCapturing = false
  /// 屏幕采集的投影令牌 / 虚拟显示器 / 帧读取器 / 回调线程。
  private var screenProjection: MediaProjection? = null
  private var screenVirtualDisplay: VirtualDisplay? = null
  private var screenImageReader: ImageReader? = null
  private var screenThread: HandlerThread? = null
  /// 屏幕采集启动请求的回执；等授权弹窗返回后才回。
  private var pendingScreenResult: MethodChannel.Result? = null
  /// 上一帧上行时间（elapsedRealtime）：限制到 10fps，避免把无线带宽打满。
  private var lastVideoFrameAt = 0L
  /// 屏幕上行的 H.264 编码器（协商出 h264 且本机有硬编时才建；失败即回落 JPEG）。
  private var screenEncoder: H264FrameEncoder? = null
  /// 上行 AAC 编码器（懒建：只有协商出 AAC 且真要发音频时才实例化）。
  private val aacEncoderLazy by lazy { AacFrameEncoder() }
  /// 下行 AAC 解码器（同上）。
  private val aacDecoderLazy by lazy { AacFrameDecoder() }
  /// 屏幕上行当前实际编码：`h264` / `mjpeg`。编码器失灵后立刻改回 mjpeg，
  /// 每帧都带这个标签上行，对端不会按错格式解。
  @Volatile
  private var screenVideoCodec = "mjpeg"
  /// 屏幕上行编码器不可用的原因（进诊断/回执，不吞掉）。
  private var screenEncodeFailure = ""
  /// 启动请求带的编码与码率：授权回调是异步的，先存着。
  private var pendingScreenCodec = "mjpeg"
  private var pendingScreenBitrate = 0

  /// 系统声采集（AudioPlaybackCapture）：MediaProjection 令牌 / 采集轨道 / 线程。
  /// 每次会话都要用户重新授权；未授权、低版本或初始化失败一律回执 unsupported。
  private var projection: MediaProjection? = null
  private var systemAudioRecord: AudioRecord? = null
  private var systemAudioThread: Thread? = null

  /// 系统声采集循环标志；置 false 后线程退出并释放轨道与投影令牌。
  @Volatile
  private var systemAudioCapturing = false
  /// 推流期间静音本机外放时记录的音量下标；null 表示当前没有改动本机音量。
  private var systemAudioSavedVolume: Int? = null

  /// 等待屏幕录制授权结果的调用回执；结果经 [onActivityResult] 回包。
  private var pendingProjectionResult: MethodChannel.Result? = null

  /// 等待「接收目录」选择结果的调用回执。
  private var pendingIncomingDirResult: MethodChannel.Result? = null

  /// 等待授权期间暂存的采集规格；授权通过后按此规格建轨道。
  private var pendingSystemAudioSpec: AudioSpecConfig = AudioSpecConfig(44100, 1, 16)

  /// 后台音频保活的唤醒锁 / Wi-Fi 锁：熄屏后 CPU 与无线收发不被挂起，
  /// 对端声音才能持续播下去。只在有喇叭会话时持有，会话结束即释放。
  private var audioWakeLock: PowerManager.WakeLock? = null
  private var audioWifiLock: WifiManager.WifiLock? = null

  /// 上一次 /proc/stat 采样基线，用于计算两次之间的 CPU 占用。
  private var lastCpuTotal: Long = 0
  private var lastCpuIdle: Long = 0

  /// 上一次 TrafficStats 累计基线，用于计算网络速率。
  private var lastRxBytes: Long = 0
  private var lastTxBytes: Long = 0
  private var lastNetAt: Long = 0

  /// 运行时权限请求回调挂起项；系统弹窗结果经 [onRequestPermissionsResult] 回传。
  private var pendingPermissionResult: MethodChannel.Result? = null

  companion object {
    private const val LOG_TAG = "MeshPlatform"
    const val CHANNEL = "com.devicemesh/control"
    private const val PERMISSION_REQUEST_CODE = 1001

    /// 屏幕录制（MediaProjection）授权请求码；授权结果在 [onActivityResult] 回包。
    private const val PROJECTION_REQUEST_CODE = 1002
    /// 屏幕画面采集（投屏 / 副屏）的授权请求码，与系统声采集分开。
    private const val PROJECTION_REQUEST_CODE_SCREEN = 1003
    /// 接收目录（SAF 文件夹选择器）的请求码。
    private const val INCOMING_DIR_REQUEST_CODE = 1004

    /// 投屏长边上限（像素）与 JPEG 质量、最小帧间隔（10fps）。
    private const val VIDEO_FRAME_MAX_LONG_SIDE = 960
    // 画质旋钮运行期可热调（接收端按链路下发），因此用 @Volatile 变量而非常量。
    @Volatile private var videoFrameQuality = 60
    @Volatile private var videoFrameMinIntervalMs = 100L

    /// 采集 / 回放块大小（字节）：按 [millis] 毫秒与协商规格的声道、位深算。
    /// 块越大端到端延迟越高（对端听到的声音越滞后），20ms 是延迟与线程唤醒
    /// 开销的折中；下限 512 字节避免低采样率 / 低位深时 reads 过碎。
    fun chunkBytes(spec: AudioSpecConfig, millis: Int = 20): Int {
      val bytesPerSample = (spec.bitDepth / 8).coerceAtLeast(1)
      return maxOf(512, spec.sampleRate * millis / 1000 * spec.channels * bytesPerSample)
    }

    /// 采集轨道缓冲：留两块（约 40ms）吸收线程唤醒抖动，又不至于堆积延迟。
    fun recordBufferBytes(spec: AudioSpecConfig, minBuffer: Int): Int =
      maxOf(minBuffer, chunkBytes(spec, 20) * 2)

    /// 本地网络 / 附近设备权限：常量随 SDK 版本演进，用字符串字面量避免
    /// 在旧 compileSdk 下引用不存在的 Manifest 常量导致编译失败。
    /// Android 13(API33) 起「发通知」是运行时权限，需在 manifest 声明并请求。
    private const val PERMISSION_POST_NOTIFICATIONS =
      "android.permission.POST_NOTIFICATIONS"

    /// 跨设备通知的渠道 id（与前台服务渠道分开，便于用户单独静音）。
    private const val CHANNEL_REMOTE_NOTIFY = "devicemesh_remote_notify"

    private const val PERMISSION_NEARBY_WIFI_DEVICES =
      "android.permission.NEARBY_WIFI_DEVICES"
    private const val PERMISSION_LOCAL_NETWORK =
      "android.permission.ACCESS_LOCAL_NETWORK"

    /// 需要运行时弹窗授权的基础危险权限；VIBRATE 为安装期权限，无需申请。
    private val baseRuntimePermissions = listOf(
      android.Manifest.permission.CAMERA,
      android.Manifest.permission.RECORD_AUDIO,
      android.Manifest.permission.BLUETOOTH_CONNECT,
      android.Manifest.permission.BLUETOOTH_SCAN,
    )

    /// 协商音频规格：采样率 / 声道数 / 位宽；缺省回落 44.1kHz / 单声道 / 16bit。
    data class AudioSpecConfig(
      val sampleRate: Int,
      val channels: Int,
      val bitDepth: Int,
    ) {
      val channelIn: Int
        get() = if (channels == 1) AudioFormat.CHANNEL_IN_MONO
        else AudioFormat.CHANNEL_IN_STEREO
      val channelOut: Int
        get() = if (channels == 1) AudioFormat.CHANNEL_OUT_MONO
        else AudioFormat.CHANNEL_OUT_STEREO
      val encoding: Int
        get() = when (bitDepth) {
          8 -> AudioFormat.ENCODING_PCM_8BIT
          24 -> AudioFormat.ENCODING_PCM_24BIT_PACKED
          32 -> AudioFormat.ENCODING_PCM_32BIT
          else -> AudioFormat.ENCODING_PCM_16BIT
        }
    }

    /// 从 Dart 下发的 spec map 解析规格；字段缺失或越界按默认值回落，不抛异常。
    fun parseAudioSpec(args: Map<String, Any?>?): AudioSpecConfig {
      val sampleRate = (args?.get("sampleRate") as? Number)?.toInt()
        ?.coerceIn(8000, 192000) ?: 44100
      val channels = (args?.get("channels") as? Number)?.toInt()
        ?.coerceIn(1, 2) ?: 1
      val bitDepth = (args?.get("bitDepth") as? Number)?.toInt()
        ?.coerceIn(8, 32) ?: 16
      return AudioSpecConfig(sampleRate, channels, bitDepth)
    }
  }

  /// 按当前 SDK 版本组装运行时权限：
  /// - API 31..36：本地设备发现受 NEARBY_WIFI_DEVICES 管控；
  /// - API 37+：本地网络访问改用 ACCESS_LOCAL_NETWORK。
  /// 缺失对应权限时，本地 UDP 发包会被系统拦截并返回 EPERM。
  private fun activeRuntimePermissions(): List<String> {
    val perms = baseRuntimePermissions.toMutableList()
    when {
      Build.VERSION.SDK_INT >= 37 -> perms.add(PERMISSION_LOCAL_NETWORK)
      Build.VERSION.SDK_INT >= 31 -> perms.add(PERMISSION_NEARBY_WIFI_DEVICES)
    }
    if (Build.VERSION.SDK_INT >= 33) perms.add(PERMISSION_POST_NOTIFICATIONS)
    return perms
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
    acquireMulticastLock()
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        // 采集：电池 / 内存 / CPU / 存储 / 网络 / 进程概览
        "getTelemetry" -> try {
          result.success(telemetry())
        } catch (e: Exception) {
          // 个别 ROM 系统服务异常时回 error，避免静默挂起不回包；Dart 侧接住返空快照。
          result.error("telemetry_failed", e.message, null)
        }

        // 采集：已连接蓝牙设备枚举
        "getBluetooth" -> try {
          result.success(bluetoothDevices())
        } catch (e: Exception) {
          result.error("bluetooth_failed", e.message, null)
        }

        // 权限：拉起系统运行时授权弹窗并回传结果；查询当前授权状态
        "requestRuntimePermissions" -> requestRuntimePermissions(result)
        "getPermissionStatus" -> result.success(permissionStatus())

        // 通知：读取活跃通知 / 查询通知使用权 / 跳转系统通知设置
        "getActiveNotifications" -> result.success(activeNotifications())
        "isNotificationAccessEnabled" ->
            result.success(mapOf("enabled" to notificationAccessEnabled()))
        "openNotificationSettings" -> {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
            result.success(true)
        }
        // 本机通知：对端通知流转过来时弹本机通知栏，用户不在应用里也能看见
        "showLocalNotification" -> result.success(
          showLocalNotification(
            call.argument<String>("title").orEmpty(),
            call.argument<String>("body").orEmpty(),
          )
        )

        // 剪贴板：读取当前主剪贴板（Android 12+ 后台读取受限）
        "getClipboard" -> result.success(readClipboard())

        // 剪贴板：写入本机剪贴板（对端复制的内容落到本机）
        "setClipboard" -> result.success(setClipboardText(call.argument<String>("text")))

        // 剪贴板：启停变更监听（变化后主动推给对端）
        "clipboardWatch" ->
          result.success(clipboardWatch(call.argument<Boolean>("enabled") ?: false))

        // 用系统里能打开该文件的应用打开收件箱文件（经 FileProvider 授权）
        "openPath" -> result.success(openPath(call.argument<String>("path")))
        "launchInstaller" -> result.success(launchInstaller(call.argument<String>("path")))

        // 媒体：读取当前活跃媒体会话状态
        "getMediaState" -> result.success(readMediaState())

        // 被控：统一命令分发（音量 / 亮度 / 闪光灯 / 响铃 / 媒体键等）
        "executeCommand" -> {
          val command = call.argument<String>("command")
          val args = call.argument<Map<String, Any?>>("args") ?: emptyMap()
          result.success(executeCommand(command, args))
        }

        // 外置麦克风：启动 / 停止采集，PCM 块经 onAudioFrame 回传 Dart 码流通道
        "startMicCapture" -> startMicCapture(result, call.argument<Map<String, Any?>>("spec"))
        "stopMicCapture" -> {
          stopMicCapture()
          result.success(true)
        }

        // 系统声上行：AudioPlaybackCapture 采集本机系统回放声（Android 10+，
        // 需用户授权一次屏幕录制）。PCM 块经 onAudioFrame 回传 Dart 码流通道。
        "startSystemAudioCapture" -> startSystemAudioCapture(
          result,
          call.argument<Map<String, Any?>>("spec"),
        )
        "stopSystemAudioCapture" -> {
          stopSystemAudioCapture()
          result.success(true)
        }

        // 后台音频保活：有活跃喇叭会话时挂前台服务 + 唤醒锁，让声音在
        // 后台 / 熄屏后继续走；会话结束立即释放，不留常驻耗电。
        "setBackgroundAudio" -> {
          setBackgroundAudio(call.argument<Boolean>("enabled") ?: false)
          result.success(true)
        }

        // 扬声器回放：对端推来的 PCM 块写入 AudioTrack 外放；停止时释放
        "playAudioFrame" -> {
          playAudioFrame(
            call.argument<ByteArray>("payload"),
            call.argument<Map<String, Any?>>("spec"),
            result,
          )
        }
        "stopSpeakerPlayback" -> {
          stopSpeakerPlayback()
          result.success(true)
        }

        // 连接常驻：锁屏 / 熄屏 / 切后台时用前台服务托住进程与 Wi-Fi 射频。
        // 桌面端没有这个语义（进程不会因切窗口被回收），如实回 unsupported。
        "startSessionKeepAlive" -> {
          SessionKeepAliveService.start(this)
          result.success(mapOf("success" to true, "message" to "后台连接常驻已开启"))
        }
        "stopSessionKeepAlive" -> {
          SessionKeepAliveService.stop(this)
          result.success(mapOf("success" to true, "message" to "后台连接常驻已关闭"))
        }

        // 摄像头采集：启动 / 停止预览帧采集，帧经 onVideoFrame 上行；
        // 渲染：对端视频帧写入渲染管线（当前管线待落地，回 unsupported）
        "listCameras" -> result.success(listCameraDevices())
        "setCameraControls" -> {
          setCameraControls(
            result,
            call.argument<Boolean>("autoExposure"),
            (call.argument<Number>("exposureNs"))?.toLong(),
            call.argument<Boolean>("autoFocus"),
            call.argument<Number>("focusDistance")?.toDouble(),
          )
        }
        "startCameraCapture" -> startCameraCapture(
          result,
          call.argument<Map<String, Any?>>("spec"),
          call.argument<String>("codec"),
          (call.argument<Number>("bitrate"))?.toInt() ?: 0,
          call.argument<String>("facing"),
          call.argument<String>("cameraId"),
        )
        "stopCameraCapture" -> {
          stopCameraCapture()
          result.success(true)
        }
        // 视频 sink 的帧在 Dart 侧直接解码显示，原生没有渲染资源；
        // 这条是对称的「停止」收尾，如实回答已停止。
        "stopVideoRender" -> result.success(
          mapOf("success" to true, "message" to "视频预览已停止")
        )

        "renderVideoFrame" -> {
          renderVideoFrame(call.argument<ByteArray>("payload"), result)
        }

        // 入站 H.264 解码：Annex-B → JPEG。Dart 拿到 JPEG 后走 Image.memory，
        // 渲染层零改动；解不出来就回 null，由 Dart 侧按失败计数决定是否放弃。
        "decodeH264Frame" -> decodeH264Frame(call.arguments as? ByteArray, result)

        // 接收目录（SAF）：让收到的文件直接落在用户挑的文件夹里，而不是应用私有目录。
        "pickIncomingDir" -> {
          pendingIncomingDirResult?.success(
            mapOf("success" to false, "error" to "已有选择正在进行")
          )
          pendingIncomingDirResult = result
          try {
            startActivityForResult(IncomingDirSaf.pickerIntent(), INCOMING_DIR_REQUEST_CODE)
          } catch (e: Exception) {
            pendingIncomingDirResult = null
            result.success(mapOf("success" to false, "error" to "打不开文件夹选择器：${e.message}"))
          }
        }

        "incomingDirInfo" -> result.success(IncomingDirSaf.info(this))

        "clearIncomingDir" -> {
          IncomingDirSaf.clear(this)
          result.success(IncomingDirSaf.info(this))
        }

        // 导出已收完的文件到接收目录；文件拷贝放子线程，别卡住主线程回执。
        "exportToIncomingDir" -> {
          val path = call.argument<String>("path")
          val relPath = call.argument<String>("relPath") ?: ""
          if (path.isNullOrEmpty()) {
            result.success(mapOf("success" to false, "error" to "缺少源文件路径"))
          } else {
            Thread {
              val reply = try {
                val display = IncomingDirSaf.export(this, java.io.File(path), relPath)
                mapOf("success" to true, "path" to display)
              } catch (e: Exception) {
                Log.w(LOG_TAG, "导出到接收目录失败", e)
                mapOf("success" to false, "error" to (e.message ?: "导出失败"))
              }
              runOnUiThread { result.success(reply) }
            }.start()
          }
        }

        // 原生 AAC 能力探测：能编能解才算可用（单边可用会让对端选到放不出来的编码）。
        "audioAacSupport" -> {
          val encodeAvailable = try {
            AacFrameEncoder().isAvailable()
          } catch (e: Exception) {
            false
          }
          val decodeAvailable = try {
            MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { info ->
              !info.isEncoder &&
                info.supportedTypes.any { it.equals("audio/mp4a-latm", ignoreCase = true) }
            }
          } catch (e: Exception) {
            false
          }
          val parts = mutableListOf<String>()
          parts.add(if (encodeAvailable) "MediaCodec audio/mp4a-latm 编码可用" else "无 AAC 编码器")
          parts.add(if (decodeAvailable) "解码可用" else "无 AAC 解码器")
          result.success(
            mapOf(
              "encodeAac" to encodeAvailable,
              "decodeAac" to decodeAvailable,
              "detail" to parts.joinToString("；"),
            )
          )
        }

        "audioAacEncode" -> {
          val payload = call.argument<ByteArray>("payload")
          val rate = call.argument<Int>("sampleRate") ?: 44100
          val channels = call.argument<Int>("channels") ?: 1
          val bitrate = call.argument<Int>("bitrate") ?: 64000
          if (payload == null || payload.isEmpty()) {
            result.success(ByteArray(0))
          } else {
            val encoded = try {
              aacEncoderLazy.encode(payload, rate, channels, bitrate)
            } catch (e: Exception) {
              Log.w(LOG_TAG, "AAC 编码失败", e)
              ByteArray(0)
            }
            result.success(encoded)
          }
        }

        "audioAacEncodeReset" -> {
          try {
            aacEncoderLazy.reset()
          } catch (e: Exception) {
            Log.w(LOG_TAG, "AAC 编码器复位失败", e)
          }
          result.success(null)
        }

        "audioAacDecode" -> {
          val payload = call.argument<ByteArray>("payload")
          if (payload == null || payload.isEmpty()) {
            result.success(null)
          } else {
            try {
              val pcm = aacDecoderLazy.decode(payload)
              if (pcm.isEmpty()) {
                result.success(null)
              } else {
                result.success(
                  mapOf(
                    "pcm" to pcm,
                    "sampleRate" to aacDecoderLazy.currentSampleRate,
                    "channels" to aacDecoderLazy.currentChannels,
                  )
                )
              }
            } catch (e: Exception) {
              Log.w(LOG_TAG, "AAC 解码失败", e)
              result.success(null)
            }
          }
        }

        "audioAacDecodeReset" -> {
          try {
            aacDecoderLazy.reset()
          } catch (e: Exception) {
            Log.w(LOG_TAG, "AAC 解码器复位失败", e)
          }
          result.success(null)
        }

        // 原生编解码能力探测：只回报真的能用的能力。
        "videoCodecSupport" -> {
          val decodeAvailable = try {
            h264Decoder().isAvailable()
          } catch (e: Exception) {
            false
          }
          val encodeAvailable = try {
            H264FrameEncoder().isAvailable()
          } catch (e: Exception) {
            false
          }
          val status = screenCaptureCodecStatus()
          val cameraNote = if (cameraVideoCodec == "h264") {
            "摄像头在用 H.264"
          } else if (cameraEncodeFailure.isNotEmpty()) {
            "摄像头回落 JPEG：$cameraEncodeFailure"
          } else {
            ""
          }
          val parts = mutableListOf<String>()
          parts.add(if (encodeAvailable) "MediaCodec video/avc 编码可用" else "无 H.264 编码器")
          parts.add(if (decodeAvailable) "解码可用" else "无 H.264 解码器")
          val failure = status["failure"] as? String
          if (!failure.isNullOrEmpty()) parts.add("屏幕上行回落：$failure")
          if (cameraNote.isNotEmpty()) parts.add(cameraNote)
          result.success(
            mapOf(
              "encodeH264" to encodeAvailable,
              "decodeH264" to decodeAvailable,
              "detail" to parts.joinToString("；"),
              "captureH264Active" to (status["active"] as? Boolean ?: false),
              "captureH264Status" to (status["codec"] as? String ?: "mjpeg"),
            )
          )
        }

        // 关键帧请求：解码端缺参考帧时用。手机端只有屏幕上行在编码，
        // 没有活动编码器时如实回 false。
        "requestKeyFrame" -> {
          val encoder = screenEncoder
          if (encoder == null) {
            result.success(false)
          } else {
            encoder.requestKeyFrame()
            result.success(true)
          }
        }

        // 副屏采集：启动 / 停止本机屏幕画面采集（MediaProjection），
        // 帧经 onVideoFrame 上行；真实投影管线待真机落地。
        "startScreenCapture" -> startScreenCapture(
          result,
          call.argument<String>("codec"),
          (call.argument<Number>("bitrate"))?.toInt() ?: 0,
        )
        "stopScreenCapture" -> {
          stopScreenCapture()
          result.success(true)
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

        // 回声消除开关：麦克风采集启动时决定是否挂系统 AcousticEchoCanceler。
        "setEchoCancellation" -> {
          echoCancellationEnabled = call.argument<Boolean>("enabled") ?: true
          result.success(true)
        }

        // 自启动开关：落原生 prefs，供 BootReceiver 开机读取；失败回 error 不静默挂起。
        "setAutoStart" -> {
          val enabled = call.argument<Boolean>("enabled") ?: false
          persistAutoStart(enabled)
          result.success(true)
        }

        // 电池优化白名单：Doze 会掐掉后台网络，这里只负责「查状态」和「拉起授权页」，
        // 是否放行由用户在系统弹窗里决定，应用不能也不该自行豁免。
        "batteryOptimizationStatus" -> {
          result.success(batteryOptimizationStatus())
        }
        "requestIgnoreBatteryOptimizations" -> {
          result.success(requestIgnoreBatteryOptimizations())
        }

        // 敏感值加密：Android Keystore 里的 AES-256-GCM（密钥在 TEE / StrongBox，
        // 应用不保管密钥）。低于 API 23 没有 Keystore 对称密钥，如实回失败，
        // Dart 侧会回退明文而不丢值。
        "protectSecret" -> {
          val value = call.argument<String>("value")
          val sealed = if (value.isNullOrEmpty()) null else protectSecret(value)
          result.success(
            mapOf(
              "success" to (sealed != null),
              "value" to (sealed ?: ""),
              "message" to if (sealed != null) "已加密" else "Keystore 加密不可用",
            )
          )
        }

        "unprotectSecret" -> {
          val value = call.argument<String>("value")
          val plain = if (value.isNullOrEmpty()) null else unprotectSecret(value)
          result.success(
            mapOf(
              "success" to (plain != null),
              "value" to (plain ?: ""),
              "message" to if (plain != null) "已解密" else "Keystore 解密失败",
            )
          )
        }

        // 手势控制（无障碍）：查询是否已开启 + 直接跳到系统无障碍设置页。
        // 无障碍服务不能静默授权，只能由用户自己在系统设置里打开。
        "gestureControlReady" -> result.success(MeshAccessibilityService.isReady())

        "openAccessibilitySettings" -> try {
          val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
          intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
          startActivity(intent)
          result.success(true)
        } catch (e: Exception) {
          result.error("settings_failed", e.message, null)
        }

        // 采集：本机静态硬件规格快照（CPU / 内存 / 磁盘 / 网卡 / 系统）
        "getHardwareInfo" -> try {
          result.success(hardwareInfo())
        } catch (e: Exception) {
          result.error("hardware_failed", e.message, null)
        }

        // 诊断：原生环境补充信息（机型 / 厂商 / 系统版本）+ 接口实测探测表，
        // 供诊断快照回填；读不到的项如实记 empty / error，不伪造读数。
        "getDiagnosticEnv" -> result.success(
          mapOf(
            "platform" to "android",
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "device" to Build.DEVICE,
            "product" to Build.PRODUCT,
            "osVersion" to Build.VERSION.RELEASE,
            "sdkInt" to Build.VERSION.SDK_INT,
            "probes" to diagnosticProbes(),
          )
        )

        // 诊断：把诊断日志文本落到应用私有目录，回传文件绝对路径；
        // 失败回 error，Dart 侧接住并以可复制文本兜底。
        "exportDiagnosticLog" -> try {
          val text = call.argument<String>("text") ?: ""
          val dir = File(filesDir, "diagnostics").apply { mkdirs() }
          val file = File(dir, "diagnostic-${System.currentTimeMillis()}.txt")
          file.writeText(text, Charsets.UTF_8)
          result.success(file.absolutePath)
        } catch (e: Exception) {
          result.error("diagnostic_export_failed", e.message, null)
        }

        else -> result.notImplemented()
      }
    }
  }

  /// 申请组播锁：非引用计数模式，重复持锁不会叠加；onDestroy 统一释放。
  /// 缺权限或被 ROM 限制时降级为不持锁，不阻断应用启动（局域网发现可能不可用）。
  private fun acquireMulticastLock() {
    if (multicastLock?.isHeld == true) return
    val wifi = getSystemService(Context.WIFI_SERVICE) as? WifiManager ?: return
    try {
      multicastLock = wifi.createMulticastLock("devicemesh-lan-discovery").apply {
        setReferenceCounted(false)
        acquire()
      }
    } catch (_: SecurityException) {
      // 未声明 / 未授予 CHANGE_WIFI_MULTICAST_STATE：放弃持锁，继续运行。
      multicastLock = null
    } catch (_: Exception) {
      // 其他系统侧异常同样不阻断启动。
      multicastLock = null
    }
  }

  private fun releaseMulticastLock() {
    multicastLock?.let { if (it.isHeld) it.release() }
    multicastLock = null
  }

  /** 落盘自启动开关；供 [BootReceiver] 开机读取。 */
  /// 当前是否已在「不受电池优化限制」白名单内；API 23 以下没有该机制，按已豁免处理。
  private fun batteryOptimizationStatus(): Map<String, Any?> {
    val ignoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
      val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
      power?.isIgnoringBatteryOptimizations(packageName) ?: false
    } else {
      true
    }
    return mapOf(
      "success" to true,
      "ignoring" to ignoring,
      "manufacturer" to (Build.MANUFACTURER ?: ""),
      "message" to when {
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M -> "系统无电池优化机制"
        ignoring -> "已加入电池优化白名单"
        else -> "尚未加入白名单，锁屏后可能被系统断网"
      },
    )
  }

  /// 拉起系统「允许后台不受限」授权页；用户拒绝则什么也不会发生，不算失败。
  private fun requestIgnoreBatteryOptimizations(): Map<String, Any?> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
      return mapOf("success" to false, "message" to "系统无电池优化机制")
    }
    val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
    if (power?.isIgnoringBatteryOptimizations(packageName) == true) {
      return mapOf("success" to true, "ignoring" to true, "message" to "已在白名单内")
    }
    // 优先直达本应用的豁免弹窗；个别 ROM 没有这个 Activity，回落到白名单列表页。
    val direct = Intent(
      android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
      android.net.Uri.parse("package:$packageName"),
    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return try {
      startActivity(direct)
      mapOf("success" to true, "message" to "已拉起授权页，请选择允许")
    } catch (_: Exception) {
      try {
        startActivity(
          Intent(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        mapOf("success" to true, "message" to "已打开电池优化列表，请手动允许")
      } catch (_: Exception) {
        mapOf("success" to false, "message" to "系统未提供电池优化设置页")
      }
    }
  }

  private fun persistAutoStart(enabled: Boolean) {
    prefs().edit().putBoolean(BootReceiver.KEY_AUTO_START, enabled).apply()
  }

  private fun prefs() =
    getSharedPreferences(BootReceiver.PREFS_NAME, Context.MODE_PRIVATE)

  override fun onResume() {
    super.onResume()
    acquireMulticastLock()
  }

  override fun onPause() {
    releaseMulticastLock()
    // 麦克风 / 摄像头 / 副屏采集涉隐私，退到后台即收尾；
    // 喇叭回放与系统声采集属于「当音响」场景，交给后台音频前台服务 +
    // 唤醒锁继续跑（由 setBackgroundAudio 拉起 / 释放），不在这里掐断。
    stopMicCapture()
    stopCameraCapture()
    stopScreenCapture()
    super.onPause()
  }

  override fun onDestroy() {
    releaseMulticastLock()
    stopMicCapture()
    stopSpeakerPlayback()
    stopCameraCapture()
    stopScreenCapture()
    stopSystemAudioCapture()
    setBackgroundAudio(false)
    super.onDestroy()
  }

  override fun onRequestPermissionsResult(
    requestCode: Int,
    permissions: Array<out String>,
    grantResults: IntArray,
  ) {
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    if (requestCode != PERMISSION_REQUEST_CODE) return
    val status = permissions.zip(grantResults.toList()).associate { (permission, grant) ->
      permission to (grant == PackageManager.PERMISSION_GRANTED)
    }
    pendingPermissionResult?.success(status)
    pendingPermissionResult = null
  }

  /// 拉起系统运行时授权弹窗；结果经 [onRequestPermissionsResult] 异步回传。
  private fun requestRuntimePermissions(result: MethodChannel.Result) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
      result.success(permissionStatus())
      return
    }
    pendingPermissionResult = result
    requestPermissions(activeRuntimePermissions().toTypedArray(), PERMISSION_REQUEST_CODE)
  }

  /// 各危险权限当前是否已授予。
  private fun permissionStatus(): Map<String, Any?> =
      activeRuntimePermissions().associateWith {
        checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
      }

  /// 弹一条本机通知（Android 13+ 需要 POST_NOTIFICATIONS 运行时权限）。
  ///
  /// 与通知使用权（`enabled_notification_listeners`）不是一回事：那个是"能读别人的
  /// 通知"，这个是"能往通知栏发自己的通知"。两者都要有，跨设备通知才真正"看得见"。
  private fun showLocalNotification(title: String, body: String): Boolean {
    if (title.isBlank() && body.isBlank()) return false
    // Android 13+ 未授权时 notify() 会被系统静默吞掉，如实回 false 让 Dart 侧知道。
    if (Build.VERSION.SDK_INT >= 33 &&
      checkSelfPermission(PERMISSION_POST_NOTIFICATIONS) !=
      PackageManager.PERMISSION_GRANTED
    ) {
      return false
    }
    return try {
      val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
      if (Build.VERSION.SDK_INT >= 26) {
        if (manager.getNotificationChannel(CHANNEL_REMOTE_NOTIFY) == null) {
          val channel = NotificationChannel(
            CHANNEL_REMOTE_NOTIFY,
            "跨设备通知",
            // HIGH：别的设备来的消息本来就该「冒出来」，与前台服务的常驻静默通知区分。
            NotificationManager.IMPORTANCE_HIGH,
          ).apply {
            description = "其他设备同步过来的通知"
          }
          manager.createNotificationChannel(channel)
        }
      }
      val contentIntent = Intent(this, MainActivity::class.java).apply {
        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
      }
      val pending = PendingIntent.getActivity(
        this,
        0,
        contentIntent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
      )
      val builder = Notification.Builder(this, CHANNEL_REMOTE_NOTIFY)
        .setContentTitle(title.ifBlank { "DeviceMesh" })
        .setContentText(body)
        .setStyle(Notification.BigTextStyle().bigText(body))
        // 用系统内置图标：包内没有自绘小图标，不凭空引用不存在的资源 ID。
        .setSmallIcon(android.R.drawable.ic_dialog_info)
        .setAutoCancel(true)
        .setContentIntent(pending)
      manager.notify(nextRemoteNotifyId(), builder.build())
      true
    } catch (e: Exception) {
      // 个别 ROM 拦自建通知渠道，回 false 不崩。
      Log.w(LOG_TAG, "showLocalNotification failed: ${e.message}")
      false
    }
  }

  /// 通知 id 自增，避免新通知覆盖上一条（同一 id 会替换）。
  private fun nextRemoteNotifyId(): Int =
    (SystemClock.elapsedRealtime() % 100000).toInt() + 1000

  /// 通知使用权是否已授予本应用（系统设置 → 通知使用权）。
  private fun notificationAccessEnabled(): Boolean {
    // 常量键对应 Settings.Secure.ENABLED_NOTIFICATION_LISTENERS；
    // 直接用稳定字符串键，避免各 SDK 版本常量解析差异。
    val listeners = Settings.Secure.getString(
      contentResolver,
      "enabled_notification_listeners",
    ) ?: return false
    return listeners.split(':').any { it == packageName }
  }

  /// 读取当前活跃通知；未授权或服务未连接时返回空列表，不伪造条目。
  private fun activeNotifications(): List<Map<String, Any?>> {
    if (!notificationAccessEnabled()) return emptyList()
    val service = MeshNotificationListenerService.instance ?: return emptyList()
    return service.activeNotifications().mapNotNull { sbn ->
      val extras = sbn.notification?.extras ?: return@mapNotNull null
      val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
      val body = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty()
      val appName = resolveAppName(sbn.packageName)
      mapOf(
        "timestamp" to sbn.postTime,
        "appName" to appName,
        "title" to title,
        "body" to body,
        "kind" to notificationKind(title, body),
      )
    }
  }

  /// 按包名解析应用显示名；解析失败回退包名。
  private fun resolveAppName(packageName: String): String {
    return try {
      val pm = packageManager
      val info = pm.getApplicationInfo(packageName, 0)
      pm.getApplicationLabel(info).toString()
    } catch (_: Exception) {
      packageName
    }
  }

  private fun notificationKind(title: String, body: String): String {
    val text = "$title $body"
    return when {
      text.contains("来电") || text.contains("呼叫") -> "call"
      text.contains("短信") || text.contains("消息") -> "message"
      text.contains("警告") || text.contains("错误") || text.contains("告警") -> "alert"
      text.contains("播放") || text.contains("音乐") -> "media"
      else -> "other"
    }
  }

  /// 读取主剪贴板文本 / 链接引用；读取受限或为空时返回空映射，不编造内容。
  private fun readClipboard(): Map<String, Any?> {
    val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
    val clip = clipboard?.primaryClip ?: return emptyMap()
    if (clip.itemCount == 0) return emptyMap()
    val item = clip.getItemAt(0)
    val text = item.text?.toString()
    val uri = item.uri?.toString()
    return mapOf(
      "timestamp" to System.currentTimeMillis(),
      "text" to text,
      "uri" to uri,
    )
  }

  /// 打开一个本机文件：换成 FileProvider 的 content:// 再交给系统选择应用。
  ///
  /// 文件夹不支持：Android 没有「用别的应用打开某个私有目录」的通用入口，
  /// 这里返回 false 让上层如实提示，而不是假装打开成功。
  private fun openPath(path: String?): Boolean {
    if (path.isNullOrEmpty()) return false
    val target = File(path)
    if (!target.exists()) return false
    if (target.isDirectory) return false
    return try {
      val authority = "$packageName.meshfiles"
      val uri = FileProvider.getUriForFile(this, authority, target)
      val intent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(uri, mimeOf(target.name))
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
      }
      val chooser = Intent.createChooser(intent, target.name)
      chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      startActivity(chooser)
      true
    } catch (e: Exception) {
      false
    }
  }

  /// 起 APK 安装器（自动更新下载完的那一步）。
  ///
  /// Android 8+ 要求「安装未知应用」授权，没开就返回 false，让上层弹出可照做
  /// 的提示；别在这里静默失败留个转圈。授权页面自己跳到设置里由用户动手。
  private fun launchInstaller(path: String?): Boolean {
    if (path.isNullOrEmpty()) return false
    val target = File(path)
    if (!target.exists() || target.isDirectory) return false
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
      !packageManager.canRequestPackageInstalls()
    ) {
      return false
    }
    return try {
      val uri = FileProvider.getUriForFile(this, "$packageName.meshfiles", target)
      val intent = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(uri, "application/vnd.android.package-archive")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      startActivity(intent)
      true
    } catch (e: Exception) {
      Log.w(LOG_TAG, "launchInstaller 失败: ${e.message}")
      false
    }
  }

  /// 按扩展名猜 MIME：只覆盖收件箱里最常见的几类，其余交给 */*。
  private fun mimeOf(name: String): String {
    val ext = name.substringAfterLast('.', "").lowercase()
    return when (ext) {
      "jpg", "jpeg" -> "image/jpeg"
      "png" -> "image/png"
      "gif" -> "image/gif"
      "webp" -> "image/webp"
      "mp4" -> "video/mp4"
      "webm" -> "video/webm"
      "mp3" -> "audio/mpeg"
      "m4a" -> "audio/mp4"
      "wav" -> "audio/wav"
      "pdf" -> "application/pdf"
      "txt", "log", "md" -> "text/plain"
      "apk" -> "application/vnd.android.package-archive"
      else -> "*/*"
    }
  }

  /// 写入本机剪贴板；空文本或系统拒绝时返回失败原因，不假装成功。
  private fun setClipboardText(text: String?): Map<String, Any?> {
    if (text.isNullOrEmpty()) {
      return mapOf("success" to false, "reason" to "empty")
    }
    val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
      ?: return mapOf("success" to false, "reason" to "no-service")
    return try {
      clipboard.setPrimaryClip(ClipData.newPlainText("DeviceMesh", text))
      lastClipboardText = text
      mapOf("success" to true)
    } catch (e: Exception) {
      mapOf("success" to false, "reason" to (e.message ?: "error"))
    }
  }

  /// 启停剪贴板变更监听：变化时把文本经 `onClipboardChanged` 推给 Dart。
  ///
  /// Android 10+ 只有前台应用能读剪贴板，所以后台期间监听器可能收不到变化；
  /// 这是系统限制，不做绕过，切回前台后新复制的内容照常同步。
  private fun clipboardWatch(enabled: Boolean): Map<String, Any?> {
    val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
      ?: return mapOf(
        "success" to false,
        "watching" to false,
        "reason" to "no-service",
      )
    val existing = clipboardListener
    if (enabled) {
      if (existing == null) {
        val listener = ClipboardManager.OnPrimaryClipChangedListener {
          val text = readClipboard()["text"] as? String
          if (!text.isNullOrEmpty() && text != lastClipboardText) {
            lastClipboardText = text
            runOnUiThread {
              channel?.invokeMethod(
                "onClipboardChanged",
                mapOf("timestamp" to System.currentTimeMillis(), "text" to text),
              )
            }
          }
        }
        clipboardListener = listener
        clipboard.addPrimaryClipChangedListener(listener)
      }
    } else if (existing != null) {
      clipboard.removePrimaryClipChangedListener(existing)
      clipboardListener = null
    }
    return mapOf("success" to true, "watching" to enabled)
  }

  /// 读取当前活跃媒体会话的播放状态与元数据；无会话时返回空映射。
  private fun readMediaState(): Map<String, Any?> {
    val manager = getSystemService(Context.MEDIA_SESSION_SERVICE) as? MediaSessionManager
    val component = ComponentName(this, MeshNotificationListenerService::class.java)
    val controller = manager
      ?.getActiveSessions(component)
      ?.firstOrNull()
      ?: return emptyMap()
    val playback = controller.playbackState
    val metadata = controller.metadata
    val queue = controller.queue
    val canNavigate = queue != null && queue.size > 1
    return mapOf(
      "playing" to (playback?.state == PlaybackState.STATE_PLAYING),
      "title" to metadata?.getString(MediaMetadata.METADATA_KEY_TITLE),
      "artist" to metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST),
      "positionMs" to playback?.position,
      "durationMs" to metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION),
      "hasNext" to canNavigate,
      "hasPrevious" to canNavigate,
      "muted" to false,
    )
  }

  /// 读取 /proc/stat 首行，返回 (总 jiffies, idle+jiffies)；不可读返回 null。
  private fun readCpuSnapshot(): Pair<Long, Long>? {
    return try {
      File("/proc/stat").bufferedReader().use { br ->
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
    return usage.coerceIn(0.0, 100.0)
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

  /// 本进程 PSS 内存（MB）；读取失败返回 0，不估算填充。
  private fun currentProcessPssMb(): Double {
    return try {
      Debug.getPss() / (1024.0 * 1024.0)
    } catch (_: Exception) {
      0.0
    }
  }

  /// 存储 (总容量 GB, 可用 GB)。
  private fun storageStats(): Pair<Double, Double> {
    val stat = StatFs(Environment.getDataDirectory().absolutePath)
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
    val profiles = listOf(
      BluetoothProfile.HEADSET,
      BluetoothProfile.A2DP,
      BluetoothProfile.GATT,
    )
    // address → (device, 连接的首个 profile)；不同 profile 重复出现时保留首条。
    val connected = LinkedHashMap<String, Pair<BluetoothDevice, Int>>()
    for (profile in profiles) {
      try {
        val devices: List<BluetoothDevice> = manager.getConnectedDevices(profile)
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

  private fun probeEntry(
    key: String,
    interfaceName: String,
    method: String,
    status: String,
    value: Any? = null,
    message: String = "",
  ): Map<String, Any?> = buildMap {
    put("key", key)
    put("interface", interfaceName)
    put("method", method)
    put("status", status)
    if (value != null) put("value", value)
    if (message.isNotEmpty()) put("message", message)
  }

  /// 诊断暗门：枚举本机计划读取的系统接口，逐个试跑一次，记录
  /// 接口 / 方法 / 状态（ok / empty / error）/ 取值 / 备注，随诊断日志导出回传。
  /// 读不到的项如实记 empty / error，不伪造读数。
  private fun diagnosticProbes(): List<Map<String, Any?>> {
    val probes = mutableListOf<Map<String, Any?>>()

    // 机型 / 厂商：Build 静态属性，标识本机设备型号。
    probes += probeEntry("device.model", "android.os.Build", "MODEL",
      if (Build.MODEL.isNotBlank()) "ok" else "empty", Build.MODEL)
    probes += probeEntry("device.vendor", "android.os.Build", "MANUFACTURER",
      if (Build.MANUFACTURER.isNotBlank()) "ok" else "empty", Build.MANUFACTURER)

    // 电池：电量 / 电压 / 瞬时电流。
    val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
    val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
    val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
    val pct = if (level >= 0 && scale > 0) level * 100.0 / scale else null
    val batteryStatus = batteryOptimizationStatus()
    probes += probeEntry(
      "keepalive.batteryExempt",
      "PowerManager", "isIgnoringBatteryOptimizations",
      if (batteryStatus["ignoring"] == true) "ok" else "empty",
      batteryStatus["ignoring"],
      batteryStatus["message"]?.toString() ?: "",
    )

    probes += probeEntry(
      "keepalive.session",
      "SessionKeepAliveService", "startForeground/dataSync",
      if (SessionKeepAliveService.running) "ok" else "empty",
      SessionKeepAliveService.running,
      if (SessionKeepAliveService.running) {
        "前台服务在跑，锁屏不断连"
      } else {
        "前台服务未启动：切后台可能被系统回收"
      },
    )

    // 音频效果器自检：很多机型「有 API 但设备不支持」，这项直接反映真机情况。
    val aecAvailable = runCatching {
      android.media.audiofx.AcousticEchoCanceler.isAvailable()
    }.getOrDefault(false)
    val nsAvailable = runCatching {
      android.media.audiofx.NoiseSuppressor.isAvailable()
    }.getOrDefault(false)
    probes += probeEntry(
      "audio.aec", "AcousticEchoCanceler", "isAvailable",
      if (aecAvailable) "ok" else "empty",
      aecAvailable,
      if (aecAvailable) "麦克风采集时会自动开启" else "本机不支持回声消除",
    )
    probes += probeEntry(
      "audio.noiseSuppressor", "NoiseSuppressor", "isAvailable",
      if (nsAvailable) "ok" else "empty",
      nsAvailable,
      if (nsAvailable) "麦克风采集时会自动开启" else "本机不支持降噪",
    )

    probes += probeEntry("battery.level", "ACTION_BATTERY_CHANGED", "EXTRA_LEVEL",
      if (pct != null) "ok" else "empty", pct)

    val voltageMv = battery?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1) ?: -1
    val voltageOk = voltageMv in 1..60000
    probes += probeEntry("battery.voltage", "ACTION_BATTERY_CHANGED", "EXTRA_VOLTAGE",
      if (voltageOk) "ok" else "empty",
      if (voltageOk) voltageMv / 1000.0 else null)

    val batteryService = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
    val currentNow =
      batteryService?.getLongProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW) ?: 0L
    probes += probeEntry("battery.current", "BatteryManager",
      "BATTERY_PROPERTY_CURRENT_NOW",
      if (currentNow != 0L) "ok" else "empty",
      if (currentNow != 0L) Math.abs(currentNow) / 1_000_000.0 else null)

    // 媒体音量档位 / 最大档位。
    val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val vol = am.getStreamVolume(AudioManager.STREAM_MUSIC)
    val volMax = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
    val volPct = if (volMax > 0) vol * 100.0 / volMax else vol.toDouble()
    probes += probeEntry("audio.volume", "AudioManager", "STREAM_MUSIC",
      "ok", volPct, "max=$volMax")

    // 麦克风：硬件是否具备录音功能 + 本机录音授权状态。
    val hasMic = packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE)
    val micGranted = checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
      PackageManager.PERMISSION_GRANTED
    probes += probeEntry("audio.mic", "PackageManager", "FEATURE_MICROPHONE",
      if (hasMic) "ok" else "empty", "granted=$micGranted",
      if (micGranted) "" else "录音权限未授予")

    // 当前接入的音频输入 / 输出端点名称汇总，核对喇叭 / 耳机 / 麦克风走哪条链路。
    // getDevices / productName 为 API 23+，低版本记 empty，不强行调用。
    val audioDevices: List<String> =
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
        am.getDevices(AudioManager.GET_DEVICES_INPUTS or
          AudioManager.GET_DEVICES_OUTPUTS).map { it.productName.toString() }
      } else {
        emptyList()
      }
    probes += probeEntry("audio.devices", "AudioManager", "getDevices",
      if (audioDevices.isEmpty()) "empty" else "ok",
      audioDevices.joinToString(", "))

    // 系统声上行（AudioPlaybackCapture）：API 29+ 才有；实际采集还须用户
    // 每次授权屏幕录制，这里只反映能力面与当前前台服务类型声明。
    val systemCaptureOk = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
    probes += probeEntry("audio.systemCapture", "AudioPlaybackCapture",
      "Build.VERSION.SDK_INT", if (systemCaptureOk) "ok" else "empty",
      Build.VERSION.SDK_INT,
      if (systemCaptureOk) "需用户授权屏幕录制（MediaProjection）"
      else "系统声采集需 Android 10 及以上")

    // 推流期间本机外放是否被静音；带原音量下标，下线日志据此判断
    // 「对端听不到声音」是不是本机静音把采集点一起静掉了。
    val savedVolume = systemAudioSavedVolume
    probes += probeEntry("audio.selfMute", "AudioManager", "setStreamVolume(STREAM_MUSIC)",
      if (savedVolume == null) "empty" else "ok",
      if (savedVolume == null) null else savedVolume,
      if (savedVolume == null) "未静音，本机外放正常发声"
      else "已静音本机外放，停止推流后按该下标复原")

    // 屏幕亮度（系统全局 0-255 归一化）。
    val brightnessRaw = Settings.System.getInt(contentResolver,
      Settings.System.SCREEN_BRIGHTNESS, -1)
    val brightnessOk = brightnessRaw in 0..255
    probes += probeEntry("display.brightness", "Settings.System", "SCREEN_BRIGHTNESS",
      if (brightnessOk) "ok" else "empty",
      if (brightnessOk) brightnessRaw * 100.0 / 255.0 else null)

    // 开机以来运行时长（ms）：SystemClock.elapsedRealtime 恒可读。
    probes += probeEntry("system.uptime", "SystemClock", "elapsedRealtime",
      "ok", SystemClock.elapsedRealtime())

    // 传感器清单：列出本机注册的全部传感器类型 / 厂商，便于核对可用温度 / 加速度等。
    val sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    val sensors = sensorManager?.getSensorList(Sensor.TYPE_ALL) ?: emptyList()
    val sensorNames = sensors.joinToString(", ") { "${it.name}(${it.type})" }
    probes += probeEntry("sensors.list", "SensorManager", "getSensorList(TYPE_ALL)",
      if (sensors.isNotEmpty()) "ok" else "empty", sensors.size, sensorNames)

    // HardwarePropertiesManager 温度（普通应用常被拒权限，取不到记 error / empty）。
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
      val hpm = getSystemService(Context.HARDWARE_PROPERTIES_SERVICE) as?
        HardwarePropertiesManager
      fun tempOf(type: Int): Pair<String, Any?> {
        if (hpm == null) return "empty" to null
        return try {
          val arr = hpm.getDeviceTemperatures(
            type, HardwarePropertiesManager.TEMPERATURE_CURRENT)
          val v = arr.firstOrNull()
          if (v != null && v.isFinite() && v > -20f && v < 150f) {
            "ok" to v.toDouble()
          } else {
            "empty" to null
          }
        } catch (e: SecurityException) {
          "error" to null
        } catch (e: Exception) {
          "error" to null
        }
      }
      val (cpuS, cpuV) = tempOf(HardwarePropertiesManager.DEVICE_TEMPERATURE_CPU)
      probes += probeEntry("cpu.temperature", "HardwarePropertiesManager",
        "DEVICE_TEMPERATURE_CPU", cpuS, cpuV)
      val (gpuS, gpuV) = tempOf(HardwarePropertiesManager.DEVICE_TEMPERATURE_GPU)
      probes += probeEntry("gpu.temperature", "HardwarePropertiesManager",
        "DEVICE_TEMPERATURE_GPU", gpuS, gpuV)
      val (skinS, skinV) = tempOf(HardwarePropertiesManager.DEVICE_TEMPERATURE_SKIN)
      probes += probeEntry("mainboard.temperature", "HardwarePropertiesManager",
        "DEVICE_TEMPERATURE_SKIN", skinS, skinV)
    }

    return probes
  }

  /// 采集本机遥测快照（读不到的字段返回 null，不编造读数）。
  private fun telemetry(): Map<String, Any?> {
    val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
    val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
    val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
    val temp = battery?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
    val batteryPct = if (level >= 0 && scale > 0) level * 100.0 / scale else null

    // 电池电压（mV → V）；旧机型取不到为 null。
    val voltageMv = battery?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1) ?: -1
    val voltage = if (voltageMv in 1..60000) voltageMv / 1000.0 else null
    // 瞬时电流（µA → A）；部分设备返回负值（放电方向），取绝对值。
    val batteryService =
        getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
    val currentNow =
        batteryService?.getLongProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW) ?: 0L
    val currentA = if (currentNow != 0L) Math.abs(currentNow) / 1_000_000.0 else null
    val powerW = if (voltage != null && currentA != null) currentA * voltage else null

    // CPU / GPU / 机身温度：HardwarePropertiesManager 需设备所有者 / VR 权限，
    // 普通应用通常抛 SecurityException；读不到对应类别返回 null，不估算。
    var cpuTemp: Double? = null
    var gpuTemp: Double? = null
    var skinTemp: Double? = null
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
      try {
        val hpm =
            getSystemService(Context.HARDWARE_PROPERTIES_SERVICE) as? HardwarePropertiesManager
        if (hpm != null) {
          fun firstTemp(type: Int): Double? {
            val arr = hpm.getDeviceTemperatures(
                type, HardwarePropertiesManager.TEMPERATURE_CURRENT)
            val v = arr.firstOrNull() ?: return null
            return if (v.isFinite() && v > -20f && v < 150f) v.toDouble() else null
          }
          cpuTemp = firstTemp(HardwarePropertiesManager.DEVICE_TEMPERATURE_CPU)
          gpuTemp = firstTemp(HardwarePropertiesManager.DEVICE_TEMPERATURE_GPU)
          skinTemp = firstTemp(HardwarePropertiesManager.DEVICE_TEMPERATURE_SKIN)
        }
      } catch (e: SecurityException) { /* 无权限，兜底空 */ } catch (e: Exception) { /* 兜底空 */ }
    }

    val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    val memoryInfo = ActivityManager.MemoryInfo()
    am.getMemoryInfo(memoryInfo)

    val rawProcesses = am.runningAppProcesses ?: emptyList()
    // 仅本进程 PSS 经 Debug.getPss 读取真实值；其余进程无系统逐进程 PSS 接口，
    // 置 0 不估算填充。
    val selfPssMb = currentProcessPssMb()
    val processes = rawProcesses.map { info ->
      mapOf(
        "name" to info.processName,
        "pid" to info.pid,
        "foreground" to (info.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND),
        "memoryMb" to if (info.pid == android.os.Process.myPid()) selfPssMb else 0.0,
      )
    }

    val (storageTotal, storageAvail) = storageStats()
    val (netDown, netUp) = networkRates()

    // 当前媒体音量（0-100）：STREAM_MUSIC 档位 / 最大档位归一化。
    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val maxStream = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
    val currentStream = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
    val volumePct = if (maxStream > 0) currentStream * 100.0 / maxStream else null

    // 当前屏幕亮度（0-100）：系统全局亮度 0-255 归一化；读不到为 null。
    val brightnessRaw = try {
      Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS)
    } catch (e: Exception) { -1 }
    val brightnessPct =
        if (brightnessRaw in 0..255) brightnessRaw * 100.0 / 255.0 else null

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
      "audio.volume" to volumePct,
      "display.brightness" to brightnessPct,
      "system.voltage" to voltage,
      "system.current" to currentA,
      "battery.power" to powerW,
      "cpu.temperature" to cpuTemp,
      "gpu.temperature" to gpuTemp,
      "mainboard.temperature" to skinTemp,
      "system.uptime" to SystemClock.elapsedRealtime(),
      "processes" to processes,
    )
  }

  /// 本机静态硬件规格快照。字段口径对齐 Dart `HardwareInfo` 协议模型；
  /// Android 侧不可得的条目（主板 SMBIOS、内存条明细、显卡显存、声卡枚举）
  /// 保持空列表 / null，不估算或填充占位读数。
  private fun hardwareInfo(): Map<String, Any?> {
    val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    val memoryInfo = ActivityManager.MemoryInfo()
    am.getMemoryInfo(memoryInfo)

    val stat = StatFs(Environment.getDataDirectory().absolutePath)
    val diskBytes = stat.blockSizeLong * stat.blockCountLong

    val abi = Build.SUPPORTED_ABIS.firstOrNull() ?: Build.CPU_ABI
    val coreCount = java.lang.Runtime.getRuntime().availableProcessors()
    val dm = resources.displayMetrics

    return mapOf(
      "cpu" to mapOf(
        "modelName" to "${Build.MANUFACTURER} ${Build.MODEL}".trim(),
        "physicalCores" to coreCount,
        "logicalThreads" to coreCount,
        "maxClockMhz" to null,
        "architecture" to abi,
      ),
      "memory" to mapOf(
        "totalBytes" to memoryInfo.totalMem,
        "modules" to emptyList<Map<String, Any?>>(),
      ),
      "gpus" to emptyList<Map<String, Any?>>(),
      "disks" to listOf(
        mapOf(
          "model" to "",
          "capacityBytes" to diskBytes,
          "interfaceType" to "",
          "health" to "",
        ),
      ),
      "networks" to hardwareNetworks(),
      "audio" to emptyList<Map<String, Any?>>(),
      "monitors" to listOf(
        mapOf(
          "modelName" to "",
          "name" to "${Build.MANUFACTURER} ${Build.MODEL}".trim(),
          "widthPx" to dm.widthPixels,
          "heightPx" to dm.heightPixels,
          "primary" to true,
        ),
      ),
      "osCaption" to "Android ${Build.VERSION.RELEASE}",
      "osArchitecture" to abi,
      "machineModel" to Build.MODEL,
      "kernelVersion" to (System.getProperty("os.version") ?: ""),
    )
  }

  /// 枚举本机非回环网卡；缺 MAC 地址或异常的接口跳过。
  private fun hardwareNetworks(): List<Map<String, Any?>> {
    val result = mutableListOf<Map<String, Any?>>()
    try {
      val ifaces = NetworkInterface.getNetworkInterfaces()
      while (ifaces.hasMoreElements()) {
        val iface = ifaces.nextElement()
        val mac = iface.hardwareAddress ?: continue
        if (iface.isLoopback) continue
        result.add(
          mapOf(
            "name" to iface.displayName,
            "macAddress" to formatMac(mac),
            "kind" to "unknown",
          ),
        )
      }
    } catch (_: Exception) {
      // 枚举受系统限制时返回已收集的部分，不抛异常。
    }
    return result
  }

  private fun formatMac(bytes: ByteArray): String =
    bytes.joinToString(":") { "%02X".format(it) }

  private fun ok(message: String) = mapOf(
    "success" to true,
    "errorCode" to null,
    "message" to message,
  )

  // 带结构化数据的成功回执：让发送端能立刻刷新界面，不必等下一轮遥测。
  private fun okWithData(message: String, data: Map<String, Any?>) = mapOf(
    "success" to true,
    "errorCode" to null,
    "message" to message,
    "data" to data,
  )

  private fun failed(errorCode: String, message: String) = mapOf(
    "success" to false,
    "errorCode" to errorCode,
    "message" to message,
  )

  private fun unsupported(message: String) = failed("unsupported", message)

  /// 启动外置麦克风采集：按 Dart 协商规格（缺省 44.1kHz 单声道 16-bit）循环读块，
  /// 经 `onAudioFrame` 回传 Dart 码流通道。缺录音授权或初始化失败返回失败回执，不假成功。
  private fun startMicCapture(
    result: MethodChannel.Result,
    specArgs: Map<String, Any?>?,
  ) {
    if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) !=
        PackageManager.PERMISSION_GRANTED) {
      result.success(unsupported("缺少录音权限，无法采集麦克风"))
      return
    }
    if (micCapturing) {
      result.success(ok("麦克风已在采集"))
      return
    }

    val spec = parseAudioSpec(specArgs)
    val sampleRate = spec.sampleRate
    val channelConfig = spec.channelIn
    val audioFormat = spec.encoding
    val minBuffer = AudioRecord.getMinBufferSize(sampleRate, channelConfig, audioFormat)
    val bufferSize = recordBufferBytes(spec, minBuffer)

    val record = try {
      AudioRecord(
        MediaRecorder.AudioSource.MIC,
        sampleRate,
        channelConfig,
        audioFormat,
        bufferSize,
      )
    } catch (_: Exception) {
      null
    }
    if (record == null || record.state != AudioRecord.STATE_INITIALIZED) {
      record?.release()
      result.success(unsupported("麦克风初始化失败：设备可能被占用或受限"))
      return
    }

    // 回声消除 / 降噪挂在同一个 audioSession 上；一路失败不影响采集本身。
    val sessionId = record.audioSessionId
    val aecOn = runCatching {
      if (!echoCancellationEnabled) {
        false
      } else if (android.media.audiofx.AcousticEchoCanceler.isAvailable()) {
        micEchoCanceler =
          android.media.audiofx.AcousticEchoCanceler.create(sessionId)?.apply {
            enabled = true
          }
        micEchoCanceler?.enabled == true
      } else {
        false
      }
    }.getOrDefault(false)
    val nsOn = runCatching {
      if (android.media.audiofx.NoiseSuppressor.isAvailable()) {
        micNoiseSuppressor =
          android.media.audiofx.NoiseSuppressor.create(sessionId)?.apply {
            enabled = true
          }
        micNoiseSuppressor?.enabled == true
      } else {
        false
      }
    }.getOrDefault(false)

    micRecord = record
    micCapturing = true
    record.startRecording()
    micThread = Thread {
      val block = ByteArray(chunkBytes(spec))
      while (micCapturing) {
        val read = record.read(block, 0, block.size)
        if (read > 0) {
          val chunk = if (read == block.size) block else block.copyOf(read)
          channel.invokeMethod("onAudioFrame", chunk)
        }
      }
    }
    micThread?.start()
    val extras = buildList {
      add(
        when {
          aecOn -> "回声消除已开启"
          !echoCancellationEnabled -> "回声消除已被设置关闭"
          else -> "回声消除不可用"
        }
      )
      add(if (nsOn) "降噪已开启" else "降噪不可用")
    }
    result.success(ok("麦克风采集已启动（${extras.joinToString("，")}）"))
  }

  /// 停止采集线程并释放 AudioRecord；重复调用安全。
  private fun stopMicCapture() {
    micCapturing = false
    micThread?.join(200)
    micThread = null
    // 先关效果器再放录音：反过来会出现「释放后仍被 effect 持有」的告警与残音。
    micEchoCanceler?.enabled = false
    micEchoCanceler?.release()
    micEchoCanceler = null
    micNoiseSuppressor?.enabled = false
    micNoiseSuppressor?.release()
    micNoiseSuppressor = null
    micRecord?.stop()
    micRecord?.release()
    micRecord = null
  }

  /// 启动系统声采集：本机作为音频 source 时，把系统回放声（音乐 / 视频 /
  /// 游戏）经 AudioPlaybackCapture 采上来，经 `onAudioFrame` 回传 Dart 码流通道。
  ///
  /// 走官方授权流程：Android 10+ 首次调用拉起系统「录屏 / 屏幕录制」授权弹窗，
  /// 授权结果在 [onActivityResult] 回包后才真正建轨道。低版本、拒绝授权、
  /// 令牌或轨道初始化失败一律回执 unsupported 并附可读原因，不伪造采集。
  ///
  /// 被捕获的应用按系统策略会被静音（这正是「本机不再外放、声音改由对端音响
  /// 发出」的预期表现）；只捕获 USAGE_MEDIA / USAGE_GAME，电话与助手类音频
  /// 不在捕获范围。
  private fun startSystemAudioCapture(
    result: MethodChannel.Result,
    specArgs: Map<String, Any?>?,
  ) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
      result.success(unsupported("系统声采集需 Android 10 及以上"))
      return
    }
    if (systemAudioCapturing) {
      result.success(ok("系统声已在采集"))
      return
    }
    if (pendingProjectionResult != null) {
      result.success(unsupported("正在等待屏幕录制授权，请在系统弹窗中选择允许"))
      return
    }
    val manager =
      getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
    if (manager == null) {
      result.success(unsupported("系统未提供 MediaProjectionManager"))
      return
    }
    pendingProjectionResult = result
    pendingSystemAudioSpec = parseAudioSpec(specArgs)
    // 拉起系统授权弹窗；用户允许后才拿到可用的投影令牌。
    startActivityForResult(manager.createScreenCaptureIntent(), PROJECTION_REQUEST_CODE)
  }

  /// 屏幕录制授权回调：允许则按缓存的规格建轨道，拒绝则如实回执。
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    if (requestCode == PROJECTION_REQUEST_CODE) {
      val pending = pendingProjectionResult
      pendingProjectionResult = null
      if (pending == null) return
      if (resultCode != RESULT_OK || data == null) {
        pending.success(unsupported("已拒绝屏幕录制授权，无法采集系统声"))
        return
      }
      beginSystemAudioCapture(pending, resultCode, data)
      return
    }
    if (requestCode == INCOMING_DIR_REQUEST_CODE) {
      val pending = pendingIncomingDirResult
      pendingIncomingDirResult = null
      if (pending == null) return
      val tree = data?.data
      if (resultCode != RESULT_OK || tree == null) {
        pending.success(mapOf("success" to false, "error" to "已取消选择接收目录"))
        return
      }
      val persisted = IncomingDirSaf.save(this, tree)
      pending.success(IncomingDirSaf.info(this) + mapOf(
        "success" to true,
        "persisted" to persisted,
      ))
      return
    }
    if (requestCode == PROJECTION_REQUEST_CODE_SCREEN) {
      val pending = pendingScreenResult
      pendingScreenResult = null
      if (pending == null) return
      if (resultCode != RESULT_OK || data == null) {
        pending.success(unsupported("已拒绝屏幕采集授权，无法投屏"))
        return
      }
      beginScreenCapture(pending, resultCode, data)
      return
    }
    super.onActivityResult(requestCode, resultCode, data)
  }

  /// 按授权结果创建 MediaProjection 令牌与 AudioPlaybackCapture 轨道并开始采集。
  private fun beginSystemAudioCapture(
    result: MethodChannel.Result,
    resultCode: Int,
    data: Intent,
  ) {
    val manager =
      getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
    val token = try {
      manager?.getMediaProjection(resultCode, data)
    } catch (_: Exception) {
      null
    }
    if (token == null) {
      result.success(unsupported("屏幕录制令牌获取失败（可能缺少前台服务或系统拒绝）"))
      return
    }

    // Android 14+ 使用 MediaProjection 前必须先运行 mediaProjection 类型前台服务，
    // 否则 getMediaProjection 会抛 SecurityException；这里按版本拉起最小前台服务。
    MediaProjectionService.start(this)

    token.registerCallback(
      object : MediaProjection.Callback() {
        // 系统撤销授权 / 用户停止录制：同步收尾，避免采集线程悬空。
        override fun onStop() {
          stopSystemAudioCapture()
        }
      },
      Handler(Looper.getMainLooper()),
    )

    val spec = pendingSystemAudioSpec
    val sampleRate = spec.sampleRate
    val channelConfig = spec.channelIn
    val audioFormat = spec.encoding
    val minBuffer = AudioRecord.getMinBufferSize(sampleRate, channelConfig, audioFormat)
    val bufferSize = recordBufferBytes(spec, minBuffer)

    val record = try {
      val config = AudioPlaybackCaptureConfiguration.Builder(token)
        .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
        .addMatchingUsage(AudioAttributes.USAGE_GAME)
        .build()
      AudioRecord.Builder()
        .setAudioFormat(
          AudioFormat.Builder()
            .setSampleRate(sampleRate)
            .setChannelMask(channelConfig)
            .setEncoding(audioFormat)
            .build(),
        )
        .setBufferSizeInBytes(bufferSize)
        .setAudioPlaybackCaptureConfig(config)
        .build()
    } catch (_: Exception) {
      null
    }
    if (record == null || record.state != AudioRecord.STATE_INITIALIZED) {
      record?.release()
      try {
        token.stop()
      } catch (_: Exception) {
        // 令牌已失效时 stop 也会抛；这里不影响回执。
      }
      MediaProjectionService.stop(this)
      result.success(unsupported("系统声轨道初始化失败：设备可能不支持回放捕获"))
      return
    }

    projection = token
    systemAudioRecord = record
    systemAudioCapturing = true
    try {
      record.startRecording()
    } catch (_: Exception) {
      stopSystemAudioCapture()
      result.success(unsupported("系统声采集启动失败（回放捕获未获系统放行）"))
      return
    }
    // 「本机声音借给对端」的落地语义：系统声采集期间静音本机外放，
    // 声音只从对端设备出来。回放捕获取的是流音量之前的混音，静音本机
    // 不会把上行数据一起消掉；停止采集时按原下标复原。
    muteSelfOutput()
    systemAudioThread = Thread {
      val block = ByteArray(chunkBytes(spec))
      while (systemAudioCapturing) {
        val read = record.read(block, 0, block.size)
        if (read > 0) {
          val chunk = if (read == block.size) block else block.copyOf(read)
          channel.invokeMethod("onAudioFrame", chunk)
        }
      }
    }
    systemAudioThread?.start()
    result.success(ok("系统声采集已启动"))
  }

  /// 停止系统声采集：退出采集线程、释放轨道与投影令牌、停止前台服务。
  /// 重复调用安全；系统撤销授权时由 MediaProjection.Callback 主动调用。
  private fun stopSystemAudioCapture() {
    // 停止采集即还声：推流期间静音的本机外放按记录下标复原。
    restoreSelfOutput()
    systemAudioCapturing = false
    systemAudioThread?.join(200)
    systemAudioThread = null
    systemAudioRecord?.stop()
    systemAudioRecord?.release()
    systemAudioRecord = null
    val token = projection
    projection = null
    if (token != null) {
      try {
        token.stop()
      } catch (_: Exception) {
        // 令牌已被系统回收时 stop 会抛；吞掉即可，资源已不可用。
      }
    }
    MediaProjectionService.stop(this)
  }

  /// 推流期间静音本机外放（STREAM_MUSIC）。已记录过原下标则直接返回，
  /// 避免嵌套调用把「原值」覆盖成 0、复原时静音回不去。
  private fun muteSelfOutput() {
    if (systemAudioSavedVolume != null) return
    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    try {
      val current = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
      val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
      audio.setStreamVolume(AudioManager.STREAM_MUSIC, 0, 0)
      systemAudioSavedVolume = current.coerceIn(0, max)
    } catch (_: Exception) {
      // 勿扰模式 / 系统策略可能拒绝改音量；静音失败不影响采集本身。
    }
  }

  /// 复原推流前记录的本机外放音量；没改过就什么都不做。
  private fun restoreSelfOutput() {
    val saved = systemAudioSavedVolume ?: return
    systemAudioSavedVolume = null
    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    try {
      val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
      audio.setStreamVolume(AudioManager.STREAM_MUSIC, saved.coerceIn(0, max), 0)
    } catch (_: Exception) {
      // 同上：复原失败不改状态，下次停止采集仍会尝试。
    }
  }

  /// 后台音频保活开关：开则挂 mediaPlayback 前台服务并持有唤醒锁 / Wi-Fi 锁，
  /// 关则全部释放。重复调用安全（幂等），不重复获取锁。
  private fun setBackgroundAudio(enabled: Boolean) {
    if (enabled) {
      AudioPlaybackService.start(this)
      acquireAudioLocks()
    } else {
      releaseAudioLocks()
      AudioPlaybackService.stop(this)
    }
  }

  /// 获取部分唤醒锁与高性能 Wi-Fi 锁：熄屏后 CPU 不睡、无线不被省电策略挂起。
  /// 唤醒锁带 6 小时上限兜底，避免异常退出后永久耗电。
  private fun acquireAudioLocks() {
    if (audioWakeLock == null) {
      val power = getSystemService(Context.POWER_SERVICE) as? PowerManager
      audioWakeLock = power
        ?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "devicemesh:audio")
        ?.apply {
          setReferenceCounted(false)
          acquire(6 * 60 * 60 * 1000L)
        }
    }
    if (audioWifiLock == null) {
      val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
      audioWifiLock = wifi
        ?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "devicemesh:audio")
        ?.apply {
          setReferenceCounted(false)
          acquire()
        }
    }
  }

  /// 释放唤醒锁与 Wi-Fi 锁；未持有时安全跳过。
  private fun releaseAudioLocks() {
    audioWakeLock?.let { if (it.isHeld) it.release() }
    audioWakeLock = null
    audioWifiLock?.let { if (it.isHeld) it.release() }
    audioWifiLock = null
  }

  /// 惰性创建扬声器 AudioTrack：按协商规格（缺省 44.1kHz 单声道 16-bit）配置。
  /// 初始化失败释放半成品并返回 null，由调用方回执 unsupported，不假播放。
  private fun ensureSpeakerTrack(): AudioTrack? {
    speakerTrack?.let { return it }
    val spec = speakerSpec
    val sampleRate = spec.sampleRate
    val minBuffer = AudioTrack.getMinBufferSize(
      sampleRate,
      spec.channelOut,
      spec.encoding,
    )
    val track = try {
      AudioTrack.Builder()
        .setAudioAttributes(
          AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build(),
        )
        .setAudioFormat(
          AudioFormat.Builder()
            .setSampleRate(sampleRate)
            .setChannelMask(spec.channelOut)
            .setEncoding(spec.encoding)
            .build(),
        )
        .setBufferSizeInBytes(maxOf(minBuffer, chunkBytes(spec, 20) * 2))
        .setTransferMode(AudioTrack.MODE_STREAM)
        .build()
    } catch (_: Exception) {
      null
    }
    if (track == null || track.state != AudioTrack.STATE_INITIALIZED) {
      track?.release()
      return null
    }
    // 用户选定的输出端点：取不到就在默认端点出声，不静默失败。
    val wanted = preferredOutputDeviceId
    if (wanted >= 0 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
      outputDevicesById()[wanted]?.let { device ->
        runCatching { track.setPreferredDevice(device) }
      }
    }
    speakerTrack = track
    return track
  }

  /// 系统当前可用的输出端点（按 AudioDeviceInfo.id 建索引）；API 23 以下返回空表。
  private fun outputDevicesById(): Map<Int, AudioDeviceInfo> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return emptyMap()
    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    return audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
      .associateBy { it.id }
  }

  /// 输出端点清单（id / 名称 / 是否当前选定）。
  private fun listAudioOutputs(): List<Map<String, Any?>> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return emptyList()
    val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val current = preferredOutputDeviceId
    return audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).map { device ->
      mapOf(
        "id" to device.id,
        "name" to (device.productName?.toString().orEmpty()
          .ifEmpty { "输出 ${device.id}" }),
        "default" to (device.id == current),
      )
    }
  }

  /// 回放一帧对端 PCM 块：写入 AudioTrack 外放。空块静默丢弃；
  /// 轨道初始化失败回执 unsupported。首帧 spec 决定轨道规格，中途变更不重建。
  private fun playAudioFrame(
    payload: ByteArray?,
    specArgs: Map<String, Any?>?,
    result: MethodChannel.Result,
  ) {
    if (payload == null || payload.isEmpty()) {
      result.success(true)
      return
    }
    if (specArgs != null) speakerSpec = parseAudioSpec(specArgs)
    val track = ensureSpeakerTrack()
    if (track == null) {
      result.success(unsupported("扬声器初始化失败：设备可能被占用或受限"))
      return
    }
    track.write(payload, 0, payload.size)
    result.success(true)
  }

  /// 停止回放并释放 AudioTrack；重复调用安全。
  private fun stopSpeakerPlayback() {
    speakerTrack?.let {
      try {
        it.stop()
      } catch (_: Exception) {
        // 未处于播放态时 stop 可能抛异常，忽略后释放。
      }
      it.release()
    }
    speakerTrack = null
  }

  /// 列出可用摄像头（id + 朝向 + 展示名），供界面上的「选择摄像头」。
  ///
  /// 不打开相机设备，只读 CameraCharacteristics，不占摄像头、不需要额外授权
  /// （调用方已确认 CAMERA 权限）。多摄机型（广角 / 长焦 / 外接 USB）都会列出来。
  private fun listCameraDevices(): Map<String, Any> {
    if (checkSelfPermission(android.Manifest.permission.CAMERA) !=
        PackageManager.PERMISSION_GRANTED) {
      return mapOf(
        "devices" to emptyList<Map<String, Any>>(),
        "ok" to false,
        "detail" to "缺少相机权限，无法列出摄像头",
      )
    }
    val devices = mutableListOf<Map<String, Any>>()
    return try {
      val manager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
      for (id in manager.cameraIdList) {
        var facing = ""
        try {
          when (manager.getCameraCharacteristics(id)
              .get(CameraCharacteristics.LENS_FACING)) {
            CameraMetadata.LENS_FACING_FRONT -> facing = "front"
            CameraMetadata.LENS_FACING_BACK -> facing = "back"
            CameraMetadata.LENS_FACING_EXTERNAL -> facing = "external"
          }
        } catch (_: Exception) {
          // 个别机型某些 id 取不到特性：仍列出，只是不带朝向标记。
        }
        val label = when (facing) {
          "front" -> "前置摄像头（$id）"
          "back" -> "后置摄像头（$id）"
          "external" -> "外接摄像头（$id）"
          else -> "摄像头 $id"
        }
        devices.add(
          mapOf(
            "id" to id,
            "label" to label,
            "facing" to facing,
            "active" to (id == cameraSelectedId),
          ),
        )
      }
      mapOf(
        "devices" to devices,
        "ok" to true,
        "detail" to if (devices.isEmpty()) "未检测到摄像头" else "",
      )
    } catch (e: Exception) {
      mapOf(
        "devices" to emptyList<Map<String, Any>>(),
        "ok" to false,
        "detail" to "相机状态查询失败：${e.message ?: e.javaClass.simpleName}",
      )
    }
  }

  /// 枚举本机后置 / 前置摄像头数量，供真机诊断；不打开相机设备、不占用摄像头。
  private fun describeCameras(): String {
    return try {
      val manager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
      val ids = manager.cameraIdList
      if (ids.isEmpty()) return "未检测到摄像头"
      var back = 0
      var front = 0
      for (id in ids) {
        val facing = manager.getCameraCharacteristics(id)
          .get(CameraCharacteristics.LENS_FACING)
        when (facing) {
          CameraMetadata.LENS_FACING_BACK -> back++
          CameraMetadata.LENS_FACING_FRONT -> front++
        }
      }
      buildString {
        append("检测到 ${ids.size} 颗摄像头")
        if (back > 0) append("（后置 $back")
        if (front > 0) append(if (back > 0) "，前置 $front" else "（前置 $front")
        append("）")
      }
    } catch (_: Exception) {
      "相机状态查询失败"
    }
  }

  /// 按前后摄朝向选取相机 ID；指定朝向不可用时回落列表首颗。
  private fun findCameraId(manager: CameraManager, facing: Int): String? {
    for (id in manager.cameraIdList) {
      val f = manager.getCameraCharacteristics(id)
        .get(CameraCharacteristics.LENS_FACING)
      if (f == facing) return id
    }
    return manager.cameraIdList.firstOrNull()
  }

  /// 把 YUV_420_888 图像三平面紧凑复制为裸帧字节。
  /// 注意：平面 rowStride / pixelStride 与具体机型相关，真机验收时核对 YUV 布局；
  /// 当前上行 rawYuv 裸帧，尚未接 H.264 / H.265 编码器（归属 M-D）。
  /// 按当前曝光 / 对焦设置构造一次预览请求。
  ///
  /// 每次改参数都重新构造并 `setRepeatingRequest`，不需要重建 session
  /// （Camera2 允许替换重复请求，重建会闪黑一下）。
  private fun buildCameraPreviewRequest(
    device: CameraDevice,
    surface: android.view.Surface,
  ): CaptureRequest {
    val builder = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
    builder.addTarget(surface)
    if (!cameraUseYuv) {
      builder.set(CaptureRequest.JPEG_QUALITY, videoFrameQuality.toByte())
    }
    // 曝光：手动时必须同时关掉 AE（只设曝光时间不改 AE 模式不生效）。
    if (!cameraAutoExposure && cameraExposureNs > 0L) {
      builder.set(
        CaptureRequest.CONTROL_AE_MODE,
        CameraMetadata.CONTROL_AE_MODE_OFF,
      )
      builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, cameraExposureNs)
    } else {
      builder.set(
        CaptureRequest.CONTROL_AE_MODE,
        CameraMetadata.CONTROL_AE_MODE_ON,
      )
    }
    // 对焦：手动固定焦距。LENS_FOCUS_DISTANCE 可写在 API 28 起，
    // 低版本只能关掉 AF（镜头停在当前位置），如实回执说明。
    if (!cameraAutoFocus) {
      builder.set(
        CaptureRequest.CONTROL_AF_MODE,
        CameraMetadata.CONTROL_AF_MODE_OFF,
      )
      if (android.os.Build.VERSION.SDK_INT >= 28) {
        builder.set(CaptureRequest.LENS_FOCUS_DISTANCE, cameraFocusDistance)
      }
    } else {
      builder.set(
        CaptureRequest.CONTROL_AF_MODE,
        CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
      )
    }
    return builder.build()
  }

  /// 改曝光 / 对焦：立即对当前会话生效；没在采集时只记下，下次启动生效。
  private fun setCameraControls(
    result: MethodChannel.Result,
    autoExposure: Boolean?,
    exposureNs: Long?,
    autoFocus: Boolean?,
    focusDistance: Double?,
  ): Boolean {
    if (autoExposure != null) cameraAutoExposure = autoExposure
    if (exposureNs != null) cameraExposureNs = exposureNs.coerceIn(0L, 5_000_000_000L)
    if (autoFocus != null) cameraAutoFocus = autoFocus
    if (focusDistance != null) {
      cameraFocusDistance = focusDistance.coerceIn(0.0, 20.0).toFloat()
    }
    val session = cameraSession
    val device = cameraDevice
    val surface = cameraReader?.surface
    if (session == null || device == null || surface == null) {
      result.success(okWithData("控制参数已记录，下次开始采集生效", mapOf(
        "autoExposure" to cameraAutoExposure,
        "exposureNs" to cameraExposureNs,
        "autoFocus" to cameraAutoFocus,
        "focusDistance" to cameraFocusDistance.toDouble(),
        "applied" to false,
      )))
      return true
    }
    return try {
      session.setRepeatingRequest(
        buildCameraPreviewRequest(device, surface),
        null,
        cameraHandler,
      )
      val note = buildString {
        append(if (cameraAutoExposure) "曝光自动" else "曝光手动 ${cameraExposureNs / 1_000_000}ms")
        append(" / ")
        if (cameraAutoFocus) {
          append("对焦自动")
        } else if (android.os.Build.VERSION.SDK_INT >= 28) {
          append("对焦手动 ${"%.2f".format(cameraFocusDistance)} dip")
        } else {
          append("对焦锁定（本机系统版本低于 9.0，不能设置焦距，已锁在当前位置）")
        }
      }
      result.success(okWithData(note, mapOf(
        "autoExposure" to cameraAutoExposure,
        "exposureNs" to cameraExposureNs,
        "autoFocus" to cameraAutoFocus,
        "focusDistance" to cameraFocusDistance.toDouble(),
        "applied" to true,
      )))
      true
    } catch (e: Exception) {
      result.success(unsupported("调整曝光/对焦失败：${e.message}"))
      true
    }
  }

  /// 相机的 JPEG 输出尺寸：取长边不超过 960 的最大档，避免上行压垮无线带宽；
  /// 无匹配档位时退到最小可用档，再不行退 640x480。
  private fun pickJpegSize(manager: CameraManager, cameraId: String): Pair<Int, Int> {
    val sizes = try {
      val map = manager.getCameraCharacteristics(cameraId)
        .get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
      map?.getOutputSizes(ImageFormat.JPEG)?.toList().orEmpty()
    } catch (_: Exception) {
      emptyList()
    }
    val usable = sizes.filter { it.width > 0 && it.height > 0 }
    if (usable.isEmpty()) return 640 to 480
    val fits = usable.filter { maxOf(it.width, it.height) <= VIDEO_FRAME_MAX_LONG_SIDE }
    val chosen = (if (fits.isNotEmpty()) fits else usable)
      .minByOrNull { maxOf(it.width, it.height) }
      ?: return 640 to 480
    return chosen.width to chosen.height
  }

  /// 当前摄像头采集用的朝向（`front` / `back`）；JPEG 回落重开时沿用。
  private var cameraFacingArg = "back"

  /// 用户显式选定的 cameraId（空串表示按朝向自动挑）。
  private var cameraSelectedId = ""

  /// 曝光：自动（AE）还是手动固定曝光时间（纳秒）。
  ///
  /// 为什么需要手动：逆光窗户、拍纸张、夜间拍屏幕时自动曝光会来回呼吸，
  /// 对端看到持续闪的画面。手动定住曝光时间就没这个问题。
  private var cameraAutoExposure = true
  private var cameraExposureNs = 0L

  /// 对焦：自动（连续 AF）还是手动固定焦距（屈光度，0=无限远）。
  private var cameraAutoFocus = true
  private var cameraFocusDistance = 0f

  /// 回落重开时用的空回执：这条重开是自救动作，没有调用方在等回执。
  private val noopResult = object : MethodChannel.Result {
    override fun success(result: Any?) {}
    override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {}
    override fun notImplemented() {}
  }

  /// 编码器在中途失灵后把摄像头会话换成 JPEG 重开一次（防重入）。
  private fun restartCameraInJpeg(spec: Map<String, Any?>?) {
    if (cameraFallbackRestart) return
    cameraFallbackRestart = true
    val thread = cameraThread
    val handler = cameraHandler
    if (thread == null || handler == null) {
      cameraFallbackRestart = false
      return
    }
    handler.post {
      val stillSameThread = cameraThread === thread
      cameraFallbackRestart = false
      if (!stillSameThread) return@post
      releaseCamera()
      startCameraCapture(noopResult, spec, "mjpeg", 0, cameraFacingArg, cameraSelectedId)
    }
  }

  /// YUV_420_888 的输出尺寸：同样按长边 ≤960 挑最接近的档，再对齐到偶数
  /// （NV12 要求宽高偶数）。
  private fun pickYuvSize(manager: CameraManager, cameraId: String): Pair<Int, Int> {
    val sizes = try {
      val map = manager.getCameraCharacteristics(cameraId)
        .get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
      map?.getOutputSizes(ImageFormat.YUV_420_888)?.toList().orEmpty()
    } catch (_: Exception) {
      emptyList()
    }
    val usable = sizes.filter { it.width > 1 && it.height > 1 }
    if (usable.isEmpty()) return 640 to 480
    val fits = usable.filter { maxOf(it.width, it.height) <= VIDEO_FRAME_MAX_LONG_SIDE }
    val chosen = (if (fits.isNotEmpty()) fits else usable)
      .minByOrNull { maxOf(it.width, it.height) }
      ?: return 640 to 480
    return (chosen.width / 2 * 2).coerceAtLeast(2) to
      (chosen.height / 2 * 2).coerceAtLeast(2)
  }

  /// 释放相机会话 / 设备 / ImageReader / 后台线程；逆序释放，重复调用安全。
  private fun releaseCamera() {
    cameraEncoder?.release()
    cameraEncoder = null
    cameraVideoCodec = "mjpeg"
    cameraUseYuv = false
    try { cameraSession?.stopRepeating() } catch (_: Exception) { }
    cameraSession?.close()
    cameraSession = null
    cameraDevice?.close()
    cameraDevice = null
    cameraReader?.close()
    cameraReader = null
    cameraThread?.quitSafely()
    cameraThread = null
    cameraHandler = null
    cameraCapturing = false
    lastVideoFrameAt = 0L
  }

  /// 启动摄像头预览采集（Camera2）。
  /// 接通 openCamera → CaptureSession → 预览帧循环；权限缺失 / 设备被占用 /
  /// 初始化失败均回滚半成品并回执 unsupported，不假占用相机。通道编码为
  /// MJPEG（HAL 直出 JPEG，质量 60，长边 ≤960，上限 10fps）。
  private fun startCameraCapture(
    result: MethodChannel.Result,
    specArgs: Map<String, Any?>?,
    codec: String?,
    bitrate: Int,
    facingArg: String? = null,
    cameraIdArg: String? = null,
  ) {
    if (checkSelfPermission(android.Manifest.permission.CAMERA) !=
        PackageManager.PERMISSION_GRANTED) {
      result.success(unsupported("缺少相机权限，无法采集摄像头"))
      return
    }
    if (cameraCapturing) {
      result.success(ok("摄像头已在采集"))
      return
    }

    val manager = getSystemService(Context.CAMERA_SERVICE) as CameraManager
    // 朝向：顶层参数优先（Dart 侧新入口），其次兼容塞在 spec 里的旧写法。
    // 记成成员，JPEG 回落重开时沿用同一颗摄像头，不会悄悄换到另一面。
    val wantFront = (facingArg ?: specArgs?.get("facing") as? String) == "front"
    cameraFacingArg = if (wantFront) "front" else "back"
    val facing = if (wantFront) {
      CameraMetadata.LENS_FACING_FRONT
    } else {
      CameraMetadata.LENS_FACING_BACK
    }
    // 摄像头选择：显式指定的 id 优先（多摄机型 / 外接 USB 摄像头），
    // id 不在列表里说明设备已经不在了——直接如实失败，不悄悄换成另一颗。
    val requestedId = cameraIdArg ?: specArgs?.get("cameraId") as? String ?: ""
    val resolvedId: String? = if (requestedId.isNotEmpty()) {
      if (manager.cameraIdList.contains(requestedId)) requestedId else null
    } else {
      findCameraId(manager, facing)
    }
    if (resolvedId == null) {
      val reason = if (requestedId.isNotEmpty()) {
        "选定的摄像头不在线（$requestedId）；${describeCameras()}"
      } else {
        "未检测到可用摄像头；${describeCameras()}"
      }
      result.success(unsupported(reason))
      return
    }
    val cameraId: String = resolvedId
    cameraSelectedId = cameraId

    val thread = HandlerThread("dm-camera").also { it.start() }
    val handler = Handler(thread.looper)
    // 编码选择：协商成 h264 且本机有硬编 → 走 YUV_420_888 + MediaCodec；
    // 否则沿用 Camera2 直出 JPEG（编码在 HAL 里跑，CPU 最省）。
    cameraEncoder = null
    cameraVideoCodec = "mjpeg"
    cameraEncodeFailure = ""
    var wantH264 = codec == "h264"
    if (wantH264 && !H264FrameEncoder().isAvailable()) {
      wantH264 = false
      cameraEncodeFailure = "本机没有可用的 H.264 编码器"
    }
    var frameW = 0
    var frameH = 0
    if (wantH264) {
      val (yuvW, yuvH) = pickYuvSize(manager, cameraId)
      val targetBitrate = if (bitrate > 0) {
        bitrate
      } else {
        (yuvW * yuvH * 15 * 2).coerceIn(300_000, 8_000_000)
      }
      val encoder = H264FrameEncoder()
      val failure = encoder.configure(yuvW, yuvH, targetBitrate, 15)
      if (failure == null) {
        encoder.onEncoded = { bytes, keyFrame ->
          if (bytes.isNotEmpty() && cameraCapturing) {
            emitVideoFrame(bytes, "h264", keyFrame)
          }
        }
        encoder.onFailure = { reason ->
          // 编码器中途失灵：这一帧起改发 JPEG，标签一起改，绝不错标。
          cameraEncodeFailure = reason
          cameraVideoCodec = "mjpeg"
          cameraEncoder = null
          // 摄像头会话的图像格式在 ImageReader / Surface 上就定死了，改编码必须
          // 重开会话；不重开就只能一直丢帧（界面看着像卡死）。这里换一个
          // JPEG 会话继续采，采不到才会真的没画面。
          restartCameraInJpeg(specArgs)
        }
        cameraEncoder = encoder
        cameraVideoCodec = "h264"
        frameW = yuvW
        frameH = yuvH
      } else {
        // 配不起编码器就别开 YUV 会话：YUV 帧当不了图片，开了也是空转，
        // 直接按 JPEG 会话启动并在回执里说明原因。
        cameraEncodeFailure = failure
        encoder.release()
        wantH264 = false
      }
    }
    if (!wantH264) {
      val (jpegW, jpegH) = pickJpegSize(manager, cameraId)
      frameW = jpegW
      frameH = jpegH
    }
    cameraUseYuv = wantH264
    val reader = ImageReader.newInstance(
      frameW,
      frameH,
      if (wantH264) ImageFormat.YUV_420_888 else ImageFormat.JPEG,
      2,
    )

    reader.setOnImageAvailableListener({ imageReader ->
      val image = try {
        imageReader.acquireLatestImage()
      } catch (_: Exception) {
        null
      } ?: return@setOnImageAvailableListener
      try {
        val now = SystemClock.elapsedRealtime()
        if (now - lastVideoFrameAt >= videoFrameMinIntervalMs) {
          lastVideoFrameAt = now
          val encoder = cameraEncoder
          var encoded = false
          if (encoder != null && cameraVideoCodec == "h264") {
            encoded = encoder.encodeYuv420(image, now)
          }
          if (!encoded) {
            // YUV 帧没法直接当图片显示：编码器失灵时如果还在 YUV 模式，
            // 这一帧直接丢（下一帧若仍失败，编码器已置空，画面停止但不黑屏骗人）。
            if (image.format == ImageFormat.JPEG) {
              val buffer = image.planes.firstOrNull()?.buffer
              if (buffer != null) {
                val jpeg = ByteArray(buffer.remaining())
                buffer.get(jpeg)
                if (jpeg.isNotEmpty()) emitVideoFrame(jpeg, "mjpeg", false)
              }
            }
          }
        }
      } catch (_: Exception) {
        // 单帧解析失败不中断采集循环。
      } finally {
        image.close()
      }
    }, handler)

    cameraThread = thread
    cameraHandler = handler
    cameraReader = reader
    cameraPendingResult = result
    cameraCapturing = true

    try {
      manager.openCamera(cameraId, object : CameraDevice.StateCallback() {
        override fun onOpened(device: CameraDevice) {
          cameraDevice = device
          @Suppress("DEPRECATION")
          device.createCaptureSession(
            listOf(reader.surface),
            object : CameraCaptureSession.StateCallback() {
              override fun onConfigured(session: CameraCaptureSession) {
                cameraSession = session
                try {
                  session.setRepeatingRequest(
                    buildCameraPreviewRequest(device, reader.surface),
                    null,
                    handler,
                  )
                  val codecNote = if (cameraVideoCodec == "h264") {
                    "H.264"
                  } else if (cameraEncodeFailure.isEmpty()) {
                    "JPEG"
                  } else {
                    "JPEG（H.264 回落：$cameraEncodeFailure）"
                  }
                  cameraPendingResult?.success(
                    ok("摄像头采集已启动 ${frameW}x$frameH / $codecNote")
                  )
                } catch (e: Exception) {
                  releaseCamera()
                  cameraPendingResult?.success(unsupported("预览会话启动失败：${e.message}"))
                }
                cameraPendingResult = null
              }

              override fun onConfigureFailed(session: CameraCaptureSession) {
                releaseCamera()
                cameraPendingResult?.success(unsupported("预览会话配置失败"))
                cameraPendingResult = null
              }
            },
            handler,
          )
        }

        override fun onDisconnected(device: CameraDevice) {
          releaseCamera()
          cameraPendingResult?.success(unsupported("摄像头已断开"))
          cameraPendingResult = null
        }

        override fun onError(device: CameraDevice, error: Int) {
          releaseCamera()
          cameraPendingResult?.success(unsupported("摄像头打开失败（错误码 $error）"))
          cameraPendingResult = null
        }
      }, handler)
    } catch (e: Exception) {
      releaseCamera()
      result.success(unsupported("摄像头打开异常：${e.message}"))
    }
  }

  /// 停止摄像头采集；重复调用安全。
  private fun stopCameraCapture() {
    releaseCamera()
  }

  /// 渲染对端视频帧：解码 / 渲染管线待真机落地，当前回 unsupported。
  private fun renderVideoFrame(payload: ByteArray?, result: MethodChannel.Result) {
    if (payload == null || payload.isEmpty()) {
      result.success(true)
      return
    }
    // TODO(真机): 解码对端视频帧并渲染到预览视图；当前管线待落地。
    result.success(unsupported("视频画面渲染尚未接入（解码 / 渲染管线待落地）"))
  }

  /// 启动本机屏幕采集（副屏 / 投屏源）：先拉起系统屏幕捕获授权，授权返回后
  /// 再建虚拟显示器与帧读取器；每帧压 JPEG 经 onVideoFrame 上行。
  /// 入站 H.264 解码器：按需创建并长期保留（重建要重新等 SPS，成本高于解码）。
  private var h264DecoderInstance: H264FrameDecoder? = null

  private fun h264Decoder(): H264FrameDecoder =
    h264DecoderInstance ?: H264FrameDecoder().also { h264DecoderInstance = it }

  /// 解一帧对端 H.264，成功回 JPEG 字节，失败回 null（不抛异常、不静默挂起）。
  private fun decodeH264Frame(payload: ByteArray?, result: MethodChannel.Result) {
    if (payload == null || payload.isEmpty()) {
      result.success(null)
      return
    }
    val jpeg = try {
      h264Decoder().decode(payload)
    } catch (e: Exception) {
      android.util.Log.w("MeshH264", "解码入站帧失败", e)
      null
    }
    result.success(jpeg)
  }

  private fun startScreenCapture(
    result: MethodChannel.Result,
    codec: String?,
    bitrate: Int,
  ) {
    if (screenCapturing && screenVirtualDisplay != null) {
      result.success(ok("屏幕采集已在运行"))
      return
    }
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) {
      result.success(unsupported("屏幕采集需 Android 5.0 及以上"))
      return
    }
    val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
    if (manager == null) {
      result.success(unsupported("系统未提供屏幕捕获服务"))
      return
    }
    pendingScreenResult = result
    pendingScreenCodec = if (codec == "h264") "h264" else "mjpeg"
    pendingScreenBitrate = bitrate
    try {
      startActivityForResult(manager.createScreenCaptureIntent(), PROJECTION_REQUEST_CODE_SCREEN)
    } catch (_: Exception) {
      pendingScreenResult = null
      result.success(unsupported("拉起屏幕采集授权失败"))
    }
  }

  /// 授权通过后建 MediaProjection → VirtualDisplay → ImageReader，逐帧压 JPEG 上行。
  /// 尺寸按长边 960 以内等比缩放（投屏看的是布局，不是像素级细节），10fps 限速。
  private fun beginScreenCapture(
    result: MethodChannel.Result,
    resultCode: Int,
    data: Intent,
  ) {
    val manager =
      getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
    val token = try {
      manager?.getMediaProjection(resultCode, data)
    } catch (_: Exception) {
      null
    }
    if (token == null) {
      result.success(unsupported("屏幕投影令牌获取失败（可能缺前台服务或系统拒绝）"))
      return
    }

    val metrics = resources.displayMetrics
    val (width, height) = scaledVideoSize(metrics.widthPixels, metrics.heightPixels)
    val reader = try {
      ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
    } catch (_: Exception) {
      null
    }
    if (reader == null) {
      try {
        token.stop()
      } catch (_: Exception) {
        // 令牌已失效时 stop 也会抛；不影响回执。
      }
      result.success(unsupported("屏幕帧缓冲创建失败"))
      return
    }

    val thread = HandlerThread("devicemesh-screen").also { it.start() }
    val handler = Handler(thread.looper)

    // 系统撤销授权（用户在通知栏停止投屏）时同步释放，不留悬挂虚拟屏。
    try {
      token.registerCallback(object : MediaProjection.Callback() {
        override fun onStop() {
          stopScreenCapture()
        }
      }, handler)
    } catch (_: Exception) {
      // 注册失败不影响采集本身。
    }

    val display = try {
      token.createVirtualDisplay(
        "DeviceMeshScreen",
        width,
        height,
        metrics.densityDpi,
        DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
        reader.surface,
        null,
        handler,
      )
    } catch (_: Exception) {
      null
    }
    if (display == null) {
      reader.close()
      thread.quitSafely()
      try {
        token.stop()
      } catch (_: Exception) {
        // 同上。
      }
      result.success(unsupported("创建虚拟显示器失败"))
      return
    }

    // H.264 编码器：协商结果是 h264 且本机有硬编才建；建不起来就如实回落
    // JPEG，并把原因记下来（回执 / 诊断都能看见），绝不发错编码标签的帧。
    screenEncoder = null
    screenVideoCodec = "mjpeg"
    screenEncodeFailure = ""
    if (pendingScreenCodec == "h264") {
      val targetBitrate = if (pendingScreenBitrate > 0) {
        pendingScreenBitrate
      } else {
        (width * height * 15 * 2).coerceIn(300_000, 8_000_000)
      }
      val encoder = H264FrameEncoder()
      val failure = encoder.configure(width, height, targetBitrate, 15)
      if (failure == null) {
        encoder.onEncoded = { bytes, keyFrame ->
          if (bytes.isNotEmpty() && screenCapturing) {
            emitVideoFrame(bytes, "h264", keyFrame)
          }
        }
        encoder.onFailure = { reason ->
          screenEncodeFailure = reason
          screenVideoCodec = "mjpeg"
          screenEncoder = null
        }
        screenEncoder = encoder
        screenVideoCodec = "h264"
      } else {
        screenEncodeFailure = failure
        encoder.release()
      }
    }

    reader.setOnImageAvailableListener({ r ->
      val image = try {
        r.acquireLatestImage()
      } catch (_: Exception) {
        null
      } ?: return@setOnImageAvailableListener
      try {
        val now = SystemClock.elapsedRealtime()
        // 限速：超频帧直接丢弃（看投屏不需要 60fps，无线带宽才是瓶颈）。
        if (now - lastVideoFrameAt >= videoFrameMinIntervalMs) {
          lastVideoFrameAt = now
          // 优先走 H.264：硬编不成 / 中途失灵的那一帧立刻回落 JPEG，
          // 并把标签改成 mjpeg 一起上行。
          val encoder = screenEncoder
          var encoded = false
          if (encoder != null && screenVideoCodec == "h264") {
            val plane = image.planes.firstOrNull()
            if (plane != null) {
              encoded = encoder.encodeRgba(
                plane.buffer,
                plane.pixelStride,
                plane.rowStride,
                width,
                height,
                now,
              )
            }
          }
          if (!encoded) {
            val jpeg = imageToJpeg(image, width, height)
            if (jpeg != null && jpeg.isNotEmpty()) {
              emitVideoFrame(jpeg, "mjpeg", false)
            }
          }
        }
      } catch (_: Exception) {
        // 单帧编码失败不影响后续帧。
      } finally {
        image.close()
      }
    }, handler)

    screenProjection = token
    screenImageReader = reader
    screenVirtualDisplay = display
    screenThread = thread
    screenCapturing = true
    result.success(ok("屏幕采集已启动 ${width}x$height"))
  }

  /// RGBA_8888 帧 → JPEG。行跨距含对齐填充，先按 rowStride 建位图再裁到有效宽度。
  private fun imageToJpeg(image: android.media.Image, width: Int, height: Int): ByteArray? {
    val plane = image.planes.firstOrNull() ?: return null
    val buffer = plane.buffer
    val pixelStride = plane.pixelStride
    val rowStride = plane.rowStride
    if (pixelStride <= 0 || rowStride <= 0 || width <= 0 || height <= 0) return null
    val rowPadding = rowStride - pixelStride * width
    val paddedWidth = width + if (rowPadding > 0) rowPadding / pixelStride else 0
    var padded: Bitmap? = null
    var cropped: Bitmap? = null
    try {
      padded = Bitmap.createBitmap(paddedWidth, height, Bitmap.Config.ARGB_8888)
      padded.copyPixelsFromBuffer(buffer)
      cropped = if (paddedWidth == width) padded else Bitmap.createBitmap(padded, 0, 0, width, height)
      val out = ByteArrayOutputStream()
      cropped.compress(Bitmap.CompressFormat.JPEG, videoFrameQuality, out)
      return out.toByteArray()
    } finally {
      if (cropped != null && cropped !== padded && !cropped.isRecycled) cropped.recycle()
      if (padded != null && !padded.isRecycled) padded.recycle()
    }
  }

  /// 按长边上限等比缩放，并取偶数（多数编码 / 显示管线对奇数尺寸不友好）。
  private fun scaledVideoSize(width: Int, height: Int): Pair<Int, Int> {
    if (width <= 0 || height <= 0) return VIDEO_FRAME_MAX_LONG_SIDE to
      (VIDEO_FRAME_MAX_LONG_SIDE * 9 / 16)
    val longSide = maxOf(width, height)
    if (longSide <= VIDEO_FRAME_MAX_LONG_SIDE) {
      return (width / 2 * 2).coerceAtLeast(2) to (height / 2 * 2).coerceAtLeast(2)
    }
    val scale = VIDEO_FRAME_MAX_LONG_SIDE.toFloat() / longSide
    val scaledW = (width * scale).toInt() / 2 * 2
    val scaledH = (height * scale).toInt() / 2 * 2
    return scaledW.coerceAtLeast(2) to scaledH.coerceAtLeast(2)
  }

  /// 停止屏幕采集并释放虚拟屏 / 帧读取器 / 投影令牌；重复调用安全。
  private fun stopScreenCapture() {
    screenCapturing = false
    screenEncoder?.release()
    screenEncoder = null
    screenVideoCodec = "mjpeg"
    try {
      screenVirtualDisplay?.release()
    } catch (_: Exception) {
      // 已释放。
    }
    screenVirtualDisplay = null
    try {
      screenImageReader?.close()
    } catch (_: Exception) {
      // 同上。
    }
    screenImageReader = null
    screenThread?.quitSafely()
    screenThread = null
    val token = screenProjection
    screenProjection = null
    if (token != null) {
      try {
        token.stop()
      } catch (_: Exception) {
        // 令牌已被系统回收。
      }
    }
    lastVideoFrameAt = 0L
  }

  /// 上行一帧视频：带编码标签（h264 / mjpeg）与是否关键帧。
  /// 老版本 Dart 只认裸字节，这里仍按 map 发；Dart 侧兼容 map 与裸字节两种。
  private fun emitVideoFrame(payload: ByteArray, codec: String, keyFrame: Boolean) {
    try {
      channel.invokeMethod(
        "onVideoFrame",
        mapOf("data" to payload, "codec" to codec, "keyframe" to keyFrame),
      )
    } catch (_: Exception) {
      // 通道已销毁（页面重建 / 进程收尾）时忽略这一帧。
    }
  }

  /// 摄像头上行的 H.264 编码器（协商 h264 且本机有硬编才建；失败即回落 JPEG）。
  private var cameraEncoder: H264FrameEncoder? = null
  @Volatile
  private var cameraVideoCodec = "mjpeg"
  private var cameraEncodeFailure = ""
  /// 当前摄像头帧读取用的图像格式：JPEG（HAL 直出）或 YUV_420_888（自己编码）。
  private var cameraUseYuv = false
  /// 回落重开防重入：编码器连续失败时不能并发重开多个会话。
  private var cameraFallbackRestart = false

  /// 屏幕上行当前的编码与不可用原因（能力探测 / 诊断用）。
  private fun screenCaptureCodecStatus(): Map<String, Any?> = mapOf(
    "codec" to screenVideoCodec,
    "failure" to screenEncodeFailure,
    "active" to (screenEncoder != null),
  )

  /// 统一命令分发：能在 Android 落地的命令映射到系统 API；未落地的回执 unsupported。
  /// 锁屏 / 注销 / 重启等受系统权限与二次确认约束，不在普通应用内强制执行。
  private fun executeCommand(
    command: String?,
    args: Map<String, Any?>,
  ): Map<String, Any?> {
    if (command == null) return failed("invalid-arg", "命令为空")
    return when (command) {
      // 画质热调：接收端按链路状况下发，MediaProjection 下一帧即按新参数编码。
      "videoQualitySet" -> {
        val quality = (args["quality"] as? Number)?.toInt() ?: 0
        val maxFps = (args["maxFps"] as? Number)?.toInt() ?: 0
        // 只求关键帧（对端解不出画面时用）：不新增命令，复用本条命令的参数，
        // 老版本收到多余参数会忽略，不会整条拒收。
        val forceKeyFrame = args["forceKeyFrame"] == true
        if (quality <= 0 && maxFps <= 0) {
          if (forceKeyFrame) {
            val encoder = screenEncoder
            if (encoder == null) {
              return mapOf(
                "success" to false,
                "message" to "当前没有在跑的 H.264 编码器",
              )
            }
            encoder.requestKeyFrame()
            return mapOf("success" to true, "message" to "已请求关键帧")
          }
          return failed("invalid-arg", "缺少 quality / maxFps")
        }
        if (forceKeyFrame) screenEncoder?.requestKeyFrame()
        if (quality > 0) videoFrameQuality = quality.coerceIn(10, 95)
        if (maxFps > 0) {
          videoFrameMinIntervalMs = (1000 / maxFps).coerceIn(33, 1000).toLong()
        }
        mapOf(
          "success" to true,
          "quality" to videoFrameQuality,
          "intervalMs" to videoFrameMinIntervalMs,
          "message" to "画质已更新",
        )
      }
      "audioOutputList" -> buildMap<String, Any?> {
        val outputs = listAudioOutputs()
        put("success", true)
        put("message", if (outputs.isEmpty()) "本机未暴露输出端点清单" else "")
        put("data", mapOf("outputs" to outputs))
      }
      "audioOutputSet" -> {
        if (!args.containsKey("deviceId")) {
          return failed("invalid-arg", "缺少 deviceId")
        }
        val raw = args["deviceId"]
        val wanted = when (raw) {
          is Number -> raw.toInt()
          is String -> raw.toIntOrNull() ?: -1
          else -> -1
        }
        if (raw is String && raw.isEmpty()) {
          // 空串 = 回到系统默认输出：清掉偏好并重建轨道。
          preferredOutputDeviceId = -1
          runCatching {
            speakerTrack?.release()
            speakerTrack = null
          }
          return ok("已改回系统默认输出")
        }
        if (wanted < 0) return failed("invalid-arg", "deviceId 需为端点编号")
        val devices = outputDevicesById()
        val device = devices[wanted] ?: return failed(
          "invalid-arg",
          "该端点当前不存在，已回落默认端点",
        )
        preferredOutputDeviceId = wanted
        // 轨道已在放音就原地切；重建会断一下声音，能原地切就不重建。
        val track = speakerTrack
        val applied = if (track != null) {
          runCatching { track.setPreferredDevice(device) }.isSuccess
        } else {
          true
        }
        return if (applied) {
          ok("输出已切换到指定音响")
        } else {
          // 原地切失败就释放轨道，下一帧按新端点重建。
          runCatching {
            speakerTrack?.release()
            speakerTrack = null
          }
          ok("轨道已重建，下一帧生效")
        }
      }
      "volumeSet" -> {
        val volume = (args["volume"] as? Number)?.toInt()
          ?: return failed("invalid-arg", "缺少 volume")
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        val target = volume.coerceIn(0, 100)
        // 档位是离散的：100 档换成 15 档必然取整，回执要报「实际落到的档位」。
        val index = (target / 100.0 * max).roundToInt().coerceIn(0, max)
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
        val applied = if (max > 0) {
          audio.getStreamVolume(AudioManager.STREAM_MUSIC) * 100.0 / max
        } else {
          target.toDouble()
        }
        okWithData("音量已调整", mapOf("volume" to applied))
      }
      "displayBrightnessSet" -> {
        val brightness = (args["brightness"] as? Number)?.toDouble()
          ?: return failed("invalid-arg", "缺少 brightness")
        val attrs = window.attributes
        attrs.screenBrightness = brightness.coerceIn(0.0, 1.0).toFloat()
        window.attributes = attrs
        okWithData(
          "亮度已调整",
          // 与遥测同口径：0-100 的百分比。
          mapOf("brightness" to window.attributes.screenBrightness * 100.0),
        )
      }
      // 外设会话起停：对端请求把本机喇叭 / 麦克风当成它的输出或输入。
      // 这里做「能力闸门」——真实帧流由媒体通道承载（喇叭 sink 走 playAudioFrame，
      // 系统声 / 麦克风 source 走 startSystemAudioCapture / startMicrophoneCapture），
      // 但闸门要如实回答本机能不能做，避免界面一按就红却说不清原因。
      "peripheralStart" -> {
        val role = args["peripheral"] as? String ?: ""
        val direction = (args["direction"] as? String) ?: "sink"
        when (role) {
          "speaker" -> if (direction == "source") {
            // 系统声上行还需用户授权屏幕录制；授权在真正启动采集时拉起。
            ok("喇叭上行已就绪（对端同意后启动系统声采集）")
          } else {
            ok("喇叭下行已就绪（等待对端推流）")
          }
          "microphone" -> if (direction == "source") {
            val granted = checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
              PackageManager.PERMISSION_GRANTED
            if (granted) ok("麦克风上行已就绪（对端同意后开始采集）")
            else failed("denied", "录音权限未授予：请先允许录音")
          } else {
            ok("麦克风下行已就绪（对端麦克风声音从本机输出播放，等待推流）")
          }
          "camera" -> if (direction == "source") {
            val granted = checkSelfPermission(android.Manifest.permission.CAMERA) ==
              PackageManager.PERMISSION_GRANTED
            if (granted) ok("摄像头上行已就绪（对端同意后开始采集）")
            else failed("denied", "相机权限未授予：请先允许相机")
          } else {
            ok("摄像头下行已就绪（对端画面直接在本机预览，等待推流）")
          }
          "radio" -> unsupported("收音机管线尚未接入")
          "extendedScreen" -> if (direction == "source") {
            // 投屏上行需要系统屏幕录制授权，授权在真正启动采集时拉起。
            ok("屏幕上行已就绪（对端同意后拉起屏幕录制授权）")
          } else {
            ok("副屏下行已就绪（对端画面直接在本机预览，等待推流）")
          }
          else -> failed(
            "invalid-arg",
            "外设类型需为 speaker / microphone / camera / radio / extendedScreen",
          )
        }
      }
      "peripheralStop" -> {
        // 停止时把三路资源一并释放；重复调用安全。
        stopMicCapture()
        stopSystemAudioCapture()
        stopSpeakerPlayback()
        ok("外设串流已停止")
      }
      // 指针注入：Android 没有系统光标，能做的只有无障碍手势注入。
      // `pointerMove` 只记录「对端以为指针在哪」（tap / scroll 用它作落点），
      // 真正落点由 tap / 短 swipe 实现，服务未开启时如实回 denied。
      "pointerMove", "pointerTap", "pointerDrag", "pointerScroll" ->
        handlePointerCommand(command, args)
      "flashlightToggle" -> {
        val on = args["on"] as? Boolean ?: true
        if (setTorch(on)) ok("闪光灯已${if (on) "开启" else "关闭"}")
        else failed("failed", "闪光灯不可用（相机被占用或缺少权限）")
      }
      // 快捷动作：用户在面板上自定义的一键操作，按 kind 分派。
      // 手机端能落地的是「启动应用」和「打开网址」；组合键 / 命令没有系统级注入权。
      "runQuickAction" -> runQuickAction(
        args["kind"] as? String ?: "",
        args["target"] as? String ?: "",
      )
      "ringPhone" -> ringPhone()
      "mediaNext", "mediaPrevious", "mediaPlayPause", "mediaStop", "mediaMuteToggle" -> {
        dispatchMediaKey(command)
        ok("媒体键已发送")
      }
      else -> unsupported("命令 $command 暂未在 Android 落地")
    }
  }

  /// 执行一条用户自定义的快捷动作。
  private fun runQuickAction(kind: String, target: String): Map<String, Any?> {
    if (kind.isBlank() && target.isBlank()) {
      return failed("invalid-arg", "快捷动作缺少类型与目标")
    }
    return when (kind) {
      "launchApp" -> launchAppByPackage(target)
      "openUrl" -> openUrlByIntent(target)
      // 如实拒绝：Android 没有免无障碍的按键注入通道，命令更没有沙箱。
      "shortcut", "runCommand" -> unsupported("手机端暂不支持该快捷动作类型（$kind）")
      else -> failed("invalid-arg", "未知的快捷动作类型：$kind")
    }
  }

  /// 按包名拉起应用。
  ///
  /// Android 11+ 的包可见性限制会让 `getLaunchIntentForPackage` 直接回 null——
  /// manifest 里已用 `<queries>` 声明「带 LAUNCHER 的 Activity」，因此能查到常规应用；
  /// 查不到时如实说明原因，不假装执行成功。
  private fun launchAppByPackage(pkg: String): Map<String, Any?> {
    val name = pkg.trim()
    if (name.isEmpty()) return failed("invalid-arg", "缺少应用包名")
    val intent = packageManager.getLaunchIntentForPackage(name)
      ?: return failed(
        "native-failed",
        "找不到可启动的应用：$name（应用未安装，或被 Android 11+ 包可见性挡住）",
      )
    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return try {
      startActivity(intent)
      ok("已启动 $name")
    } catch (e: Exception) {
      failed("native-failed", "启动失败：${e.message}")
    }
  }

  /// 用系统浏览器 / 对应应用打开网址。
  private fun openUrlByIntent(url: String): Map<String, Any?> {
    val target = url.trim()
    if (target.isEmpty()) return failed("invalid-arg", "缺少网址")
    // 只接受 http(s)：防止把 file:// 或自定义 scheme 变成任意组件拉起。
    val lower = target.lowercase()
    if (!lower.startsWith("http://") && !lower.startsWith("https://")) {
      return failed("invalid-arg", "只支持 http / https 网址")
    }
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse(target))
      .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return try {
      startActivity(intent)
      ok("已打开网址")
    } catch (e: Exception) {
      failed("native-failed", "打开失败：${e.message}")
    }
  }

  /// Keystore 里的对称密钥别名（首次加密时生成，之后复用）。
  private val secretKeyAlias = "devicemesh_secret_v1"

  /// 取（或首次生成）Keystore AES-256-GCM 密钥；API < 23 返回 null。
  private fun secretKey(): java.security.Key? {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
    val keyStore = java.security.KeyStore.getInstance("AndroidKeyStore")
    keyStore.load(null)
    (keyStore.getEntry(secretKeyAlias, null) as? java.security.KeyStore.SecretKeyEntry)
      ?.let { return it.secretKey }
    val generator = javax.crypto.KeyGenerator.getInstance(
      android.security.keystore.KeyProperties.KEY_ALGORITHM_AES,
      "AndroidKeyStore",
    )
    val spec = android.security.keystore.KeyGenParameterSpec.Builder(
      secretKeyAlias,
      android.security.keystore.KeyProperties.PURPOSE_ENCRYPT or
        android.security.keystore.KeyProperties.PURPOSE_DECRYPT,
    )
      .setBlockModes(android.security.keystore.KeyProperties.BLOCK_MODE_GCM)
      .setEncryptionPaddings(
        android.security.keystore.KeyProperties.ENCRYPTION_PADDING_NONE,
      )
      .setKeySize(256)
      .build()
    generator.init(spec)
    return generator.generateKey()
  }

  /// 加密成 `base64(iv || cipherText)`；任何异常返回 null（调用方回退明文）。
  private fun protectSecret(plain: String): String? {
    return try {
      val key = secretKey() ?: return null
      val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
      cipher.init(javax.crypto.Cipher.ENCRYPT_MODE, key)
      val iv = cipher.iv
      val sealed = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
      android.util.Base64.encodeToString(iv + sealed, android.util.Base64.NO_WRAP)
    } catch (e: Exception) {
      null
    }
  }

  /// 解密 `base64(iv || cipherText)`；格式非法 / 密钥丢失返回 null。
  private fun unprotectSecret(encoded: String): String? {
    return try {
      val key = secretKey() ?: return null
      val raw = android.util.Base64.decode(encoded, android.util.Base64.NO_WRAP)
      // GCM 的 IV 固定 12 字节，其余是密文 + 16 字节 tag。
      if (raw.size <= 12) return null
      val iv = raw.copyOfRange(0, 12)
      val sealed = raw.copyOfRange(12, raw.size)
      val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
      cipher.init(
        javax.crypto.Cipher.DECRYPT_MODE,
        key,
        javax.crypto.spec.GCMParameterSpec(128, iv),
      )
      String(cipher.doFinal(sealed), Charsets.UTF_8)
    } catch (e: Exception) {
      null
    }
  }

  /// 指针类命令的落点记忆：对端先 pointerMove 再 pointerTap，Android 没有光标，
  /// 只能把「上一次落点」记下来给后续手势用。
  private var lastPointerX = -1f
  private var lastPointerY = -1f
  private var dragStartX = -1f
  private var dragStartY = -1f

  /// 屏幕像素尺寸（API 30 起走 WindowMetrics，低版本用 DisplayMetrics）。
  private fun screenSizePx(): Pair<Int, Int> {
    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
      val bounds = windowManager.currentWindowMetrics.bounds
      bounds.width() to bounds.height()
    } else {
      val metrics = resources.displayMetrics
      metrics.widthPixels to metrics.heightPixels
    }
  }

  /// 归一化坐标（0–1）→ 屏幕像素；缺参数时返回 null，绝不默认点 (0,0)。
  private fun pointerPoint(args: Map<String, Any?>): Pair<Float, Float>? {
    val x = (args["x"] as? Number)?.toDouble()
    val y = (args["y"] as? Number)?.toDouble()
    if (x == null || y == null) return null
    val (width, height) = screenSizePx()
    if (width <= 0 || height <= 0) return null
    return (x.coerceIn(0.0, 1.0) * (width - 1)).toFloat() to
      (y.coerceIn(0.0, 1.0) * (height - 1)).toFloat()
  }

  private fun handlePointerCommand(
    command: String,
    args: Map<String, Any?>,
  ): Map<String, Any?> {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
      return unsupported("手势注入需要 Android 7.0 及以上")
    }
    val service = MeshAccessibilityService.service()
    if (service == null || !MeshAccessibilityService.isReady()) {
      return failed(
        "denied",
        "需在系统「无障碍」设置里开启 DeviceMesh 手势控制",
      )
    }
    when (command) {
      "pointerMove" -> {
        val point = pointerPoint(args)
          ?: return failed("invalid-arg", "缺少 x / y")
        lastPointerX = point.first
        lastPointerY = point.second
        return ok("落点已记录（Android 无系统光标）")
      }
      "pointerTap" -> {
        val point = pointerPoint(args)
        val x = point?.first ?: lastPointerX
        val y = point?.second ?: lastPointerY
        if (x < 0 || y < 0) return failed("invalid-arg", "未指定落点")
        lastPointerX = x
        lastPointerY = y
        val doubleTap = args["doubleTap"] as? Boolean ?: false
        val first = service.tap(x, y)
        if (!doubleTap) {
          return if (first) ok("已点击") else failed("failed", "手势注入失败")
        }
        if (!first) return failed("failed", "手势注入失败")
        // 双击：第二次点击在系统双击判窗内补上。dispatchGesture 本身是异步的，
        // 这里用主线程延迟排队补第二下，不 sleep 阻塞通道线程；80ms 远小于
        // 系统默认 ~300ms 判窗，肉眼就是一次双击。
        Handler(Looper.getMainLooper()).postDelayed(
          { service.tap(x, y) },
          80L,
        )
        return ok("已双击（第二次点击异步补发）")
      }
      "pointerScroll" -> {
        val dy = (args["dy"] as? Number)?.toDouble() ?: 0.0
        if (dy == 0.0) return failed("invalid-arg", "缺少 dy")
        val x = if (lastPointerX >= 0) lastPointerX else
          (screenSizePx().first / 2f)
        val y = if (lastPointerY >= 0) lastPointerY else
          (screenSizePx().second / 2f)
        // 一格滚轮按 120px 折算；方向与桌面一致（dy 正 = 向下翻）。
        val distance = (dy * 120).toFloat()
        val ok = service.swipe(x, y, x, (y - distance).coerceAtLeast(0f), 240L)
        return if (ok) ok("已滚动") else failed("failed", "手势注入失败")
      }
      "pointerDrag" -> {
        val phase = args["phase"] as? String ?: ""
        val point = pointerPoint(args)
        when (phase) {
          "start" -> {
            val p = point ?: return failed("invalid-arg", "缺少 x / y")
            dragStartX = p.first
            dragStartY = p.second
            lastPointerX = p.first
            lastPointerY = p.second
            return ok("拖拽起点已记录")
          }
          // move 阶段不注入：Android 无法在一次手势中途续接，等 end 一次性划线。
          "move" -> {
            if (point != null) {
              lastPointerX = point.first
              lastPointerY = point.second
            }
            return ok("拖拽中")
          }
          "end" -> {
            if (dragStartX < 0 || dragStartY < 0) {
              return failed("invalid-arg", "拖拽未开始")
            }
            val ex = if (point != null) point.first else lastPointerX
            val ey = if (point != null) point.second else lastPointerY
            val ok = service.swipe(dragStartX, dragStartY, ex, ey, 320L)
            dragStartX = -1f
            dragStartY = -1f
            return if (ok) ok("已拖拽") else failed("failed", "手势注入失败")
          }
          else -> return failed("invalid-arg", "拖拽阶段需为 start / move / end")
        }
      }
    }
    return unsupported("命令 $command 暂未在 Android 落地")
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

  /// 播放默认铃音并短振便于寻找手机；缺少 VIBRATE 权限时仅响铃。
  private fun ringPhone(): Map<String, Any?> {
    return try {
      val ringtone = RingtoneManager.getRingtone(
        this,
        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
      )
      ringtone?.play()
      vibrate()
      ok("已响铃")
    } catch (_: Exception) {
      failed("failed", "响铃失败")
    }
  }

  /// 短振一次 300ms；振动器不可用或无权限时静默跳过。
  private fun vibrate() {
    try {
      val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
        manager?.defaultVibrator
      } else {
        @Suppress("DEPRECATION")
        getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
      }
      vibrator?.vibrate(VibrationEffect.createOneShot(300, VibrationEffect.DEFAULT_AMPLITUDE))
    } catch (_: Exception) {
      // 振动不可用不阻断响铃。
    }
  }
}
