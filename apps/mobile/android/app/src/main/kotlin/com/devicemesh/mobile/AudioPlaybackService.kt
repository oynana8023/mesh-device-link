package com.devicemesh.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/// 后台音频保活前台服务。
///
/// 作用：把手机当电脑音响时，用户不会一直盯着界面——屏幕会熄、App 会退到后台。
/// 没有前台服务，进程随时可能被系统回收、音频轨道被静音。本服务以
/// `mediaPlayback` 类型常驻，配合 [MainActivity] 里的唤醒锁 / Wi-Fi 锁，
/// 让对端声音在后台继续播（或在后台继续采集本机系统声）。
///
/// 采集 / 回放本体仍在 [MainActivity]，本服务只承载前台生命周期与可见通知。
class AudioPlaybackService : Service() {

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    startInForeground()
    return START_NOT_STICKY
  }

  /// 以前台服务形态常驻；通知失败不阻断音频本体。
  private fun startInForeground() {
    val notification = buildNotification()
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        startForeground(
          NOTIFICATION_ID,
          notification,
          ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
        )
      } else {
        startForeground(NOTIFICATION_ID, notification)
      }
    } catch (_: Exception) {
      // 部分 ROM 缺通知权限时拒绝前台通知；音频仍由 Activity 侧继续。
    }
  }

  private fun buildNotification(): Notification {
    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      manager.createNotificationChannel(
        NotificationChannel(
          CHANNEL_ID,
          "后台音频",
          NotificationManager.IMPORTANCE_LOW,
        ).apply { description = "DeviceMesh 在对端设备间共享声音时显示" },
      )
      Notification.Builder(this, CHANNEL_ID)
    } else {
      @Suppress("DEPRECATION")
      Notification.Builder(this)
    }
    return builder
      .setContentTitle("DeviceMesh")
      .setContentText("正在与对端设备共享声音")
      .setSmallIcon(android.R.drawable.ic_media_play)
      .setOngoing(true)
      .build()
  }

  companion object {
    private const val CHANNEL_ID = "devicemesh_audio_playback"
    private const val NOTIFICATION_ID = 4211

    fun start(context: Context) {
      val intent = Intent(context, AudioPlaybackService::class.java)
      try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
          context.startForegroundService(intent)
        } else {
          context.startService(intent)
        }
      } catch (_: Exception) {
        // 后台启动受限时忽略；音频本体不受影响。
      }
    }

    fun stop(context: Context) {
      try {
        context.stopService(Intent(context, AudioPlaybackService::class.java))
      } catch (_: Exception) {
        // 服务已不存在，忽略。
      }
    }
  }
}
