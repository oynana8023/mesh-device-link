package com.devicemesh.mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 开机自启动接收者。
 *
 * 仅在用户于「设置」中打开自启动开关时拉起主界面；开关默认关闭。
 * 开关状态由侧车经 [MainActivity] 的 `setAutoStart` 方法写入同一原生 prefs 文件，
 * 与 Flutter 插件的设置 JSON 解耦，避免依赖插件内部文件名 / 键前缀约定。
 *
 * 真机约束：Android 后台启动 Activity 受系统与厂商省电策略限制，开机广播虽属
 * 合法后台启动场景之一，但部分 ROM 仍可能拦截；能否真正拉起需在目标机型验收。
 */
class BootReceiver : BroadcastReceiver() {

  companion object {
    /** 自启动开关所在的原生 prefs 文件（不与 Flutter shared_preferences 混用）。 */
    const val PREFS_NAME = "devicemesh_prefs"
    const val KEY_AUTO_START = "auto_start"
  }

  override fun onReceive(context: Context, intent: Intent) {
    val action = intent.action ?: return
    if (action != Intent.ACTION_BOOT_COMPLETED &&
      action != "android.intent.action.QUICKBOOT_POWERON"
    ) {
      return
    }

    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    if (!prefs.getBoolean(KEY_AUTO_START, false)) return

    val launch = Intent(context, MainActivity::class.java).apply {
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    }
    try {
      context.startActivity(launch)
    } catch (_: Exception) {
      // 后台启动被系统 / ROM 拦截：不抛异常，下次手动启动即可。
    }
  }
}
