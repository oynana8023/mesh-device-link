package com.devicemesh.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder

/// 连接常驻前台服务：锁屏 / 熄屏 / 切后台时把通道吊住。
///
/// 与 [AudioPlaybackService] 的分工：那个只在「正在共享声音」时跑，管音频轨道；
/// 本服务管**连接本身**——中继轮询、局域网直连 TCP、配对心跳都挂在 Dart isolate
/// 与原生 socket 上，App 退到后台后如果没有前台服务，进程会被系统按 LRU 回收，
/// 一回收就是「掉线」。这里以 `dataSync` 类型常驻，并持一把高性能 Wi-Fi 锁，
/// 让 Wi-Fi 射频在熄屏后不被休眠，局域网直连不掉包。
///
/// 刻意**不**持 PARTIAL_WAKE_LOCK：那会把整机 CPU 一直顶醒，续航代价过大；
/// 前台服务的进程优先级已足够，真要做深度保活需用户自己在系统里允许自启动。
class SessionKeepAliveService : Service() {

  private var wifiLock: WifiManager.WifiLock? = null


  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(
    intent: Intent?,
    flags: Int,
    startId: Int,
  ): Int {
    running = true
    startInForeground()
    acquireWifiLock()
    // START_STICKY：系统因内存压力杀进程后会自动重建服务，
    // 重建后 Dart 侧 resumeFromBackground 补齐发现与通道。
    return START_STICKY
  }

  override fun onDestroy() {
    running = false
    releaseWifiLock()
    super.onDestroy()
  }

  /// 用户从最近任务里划掉 App：不清连接，服务继续跑。
  override fun onTaskRemoved(rootIntent: Intent?) {
    // 不调用 stopSelf；返回空，让系统按 START_STICKY 策略托住。
    super.onTaskRemoved(rootIntent)
  }

  private fun startInForeground() {
    val notification = buildNotification()
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        startForeground(
          NOTIFICATION_ID,
          notification,
          ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
        )
      } else {
        startForeground(NOTIFICATION_ID, notification)
      }
    } catch (_: Exception) {
      // 个别 ROM 在缺通知权限时拒绝前台通知；连接本体仍由进程继续维持。
    }
  }

  private fun acquireWifiLock() {
    if (wifiLock != null && wifiLock?.isHeld == true) return
    try {
      val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE)
        as? WifiManager ?: return
      wifiLock = wifi
        .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "devicemesh:session")
        .apply {
          setReferenceCounted(false)
          acquire()
        }
    } catch (_: Exception) {
      // 无 Wi-Fi（纯以太网 / 模拟器）时跳过，不影响通道。
    }
  }

  private fun releaseWifiLock() {
    try {
      wifiLock?.let { if (it.isHeld) it.release() }
    } catch (_: Exception) {
      // 已释放。
    }
    wifiLock = null
  }

  private fun buildNotification(): Notification {
    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      manager.createNotificationChannel(
        NotificationChannel(
          CHANNEL_ID,
          "后台连接",
          NotificationManager.IMPORTANCE_LOW,
        ).apply { description = "DeviceMesh 在后台保持与对端设备的连接" },
      )
      Notification.Builder(this, CHANNEL_ID)
    } else {
      @Suppress("DEPRECATION")
      Notification.Builder(this)
    }
    return builder
      .setContentTitle("DeviceMesh")
      .setContentText("后台保持连接，锁屏也不掉线")
      .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
      .setOngoing(true)
      .build()
  }

  companion object {
    private const val CHANNEL_ID = "devicemesh_session_keepalive"
    private const val NOTIFICATION_ID = 4212

    /// 服务是否在跑：诊断暗门读它，回传日志里就能看出保活到底有没有生效。
    @Volatile
    var running: Boolean = false
      private set

    fun start(context: Context) {
      val intent = Intent(context, SessionKeepAliveService::class.java)
      try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
          context.startForegroundService(intent)
        } else {
          context.startService(intent)
        }
      } catch (_: Exception) {
        // 后台启动受限（厂商策略）时静默放弃；连接仍在 App 存活期内维持。
      }
    }

    fun stop(context: Context) {
      try {
        context.stopService(Intent(context, SessionKeepAliveService::class.java))
      } catch (_: Exception) {
        // 服务已不存在。
      }
    }
  }
}
