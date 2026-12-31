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

/// MediaProjection 前台服务。
///
/// Android 14(API34) 起，应用使用 MediaProjection（屏幕录制 / 系统声捕获）
/// 前必须先运行 `mediaProjection` 类型的前台服务，否则获取令牌或建轨道会抛
/// SecurityException。本服务只承载「正在把系统声音共享给对端」的通知与前台
/// 生命周期占位；采集本体仍在 [MainActivity]，停止采集时一并 stopService。
class MediaProjectionService : Service() {

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    startInForeground()
    return START_NOT_STICKY
  }

  /// 以前台服务形态常驻；通知失败不影响采集本体，仅缺少可见提示。
  private fun startInForeground() {
    val notification = buildNotification()
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
        startForeground(
          NOTIFICATION_ID,
          notification,
          ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
        )
      } else {
        startForeground(NOTIFICATION_ID, notification)
      }
    } catch (_: Exception) {
      // 部分 ROM 在未授予通知权限时拒绝前台通知；此时采集仍可继续。
    }
  }

  private fun buildNotification(): Notification {
    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      manager.createNotificationChannel(
        NotificationChannel(
          CHANNEL_ID,
          "系统声共享",
          NotificationManager.IMPORTANCE_LOW,
        ).apply { description = "DeviceMesh 采集系统声音共享给对端时显示" },
      )
      Notification.Builder(this, CHANNEL_ID)
    } else {
      @Suppress("DEPRECATION")
      Notification.Builder(this)
    }
    return builder
      .setContentTitle("DeviceMesh")
      .setContentText("正在把本机系统声音共享给对端设备")
      .setSmallIcon(android.R.drawable.ic_media_play)
      .setOngoing(true)
      .build()
  }

  companion object {
    private const val CHANNEL_ID = "devicemesh_media_projection"
    private const val NOTIFICATION_ID = 4210

    /// 拉起前台服务（Android 8+ 需 startForegroundService 才允许后台启动）。
    fun start(context: Context) {
      val intent = Intent(context, MediaProjectionService::class.java)
      try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
          context.startForegroundService(intent)
        } else {
          context.startService(intent)
        }
      } catch (_: Exception) {
        // 后台启动受限（厂商省电策略）时忽略；采集失败会由轨道初始化回执暴露。
      }
    }

    /// 停止前台服务；未启动时调用安全。
    fun stop(context: Context) {
      try {
        context.stopService(Intent(context, MediaProjectionService::class.java))
      } catch (_: Exception) {
        // 服务已不存在，忽略。
      }
    }
  }
}
