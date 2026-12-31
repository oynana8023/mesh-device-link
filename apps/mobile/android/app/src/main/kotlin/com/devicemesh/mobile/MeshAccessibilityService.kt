package com.devicemesh.mobile

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.os.Build
import android.view.accessibility.AccessibilityEvent

/**
 * 无障碍手势注入服务：让对端（电脑）能在手机屏幕上点按 / 拖动 / 滚动。
 *
 * Android 没有「系统鼠标」这个概念，能做的只有手势注入：`dispatchGesture`
 * （API 24+）把 Path 描述的触摸序列投给系统，效果等同于用户手指按在那里。
 * 所以这里不做「指针移动」，`pointerMove` 只记录坐标，真正落点是 tap / swipe。
 *
 * 服务必须在系统设置里由用户手动开启（无障碍服务不能静默授权），因此本类只
 * 提供能力与注入，开关状态由 [MainActivity] 在收到命令时如实检查并回报。
 */
class MeshAccessibilityService : AccessibilityService() {

  companion object {
    @Volatile
    private var instance: MeshAccessibilityService? = null

    /** 服务是否已连接且系统支持手势注入（API 24+）。 */
    fun isReady(): Boolean =
      instance != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N

    fun service(): MeshAccessibilityService? = instance
  }

  override fun onServiceConnected() {
    super.onServiceConnected()
    instance = this
  }

  override fun onDestroy() {
    if (instance === this) instance = null
    super.onDestroy()
  }

  override fun onInterrupt() {
    // 系统要求实现的空回调：本服务不做无障碍朗读，只做手势注入。
  }

  override fun onAccessibilityEvent(event: AccessibilityEvent?) {
    // 不关心事件流：避免监听窗口内容，隐私最小化。
  }

  /** 在 (x, y) 点一下。 */
  fun tap(x: Float, y: Float): Boolean {
    val path = Path().apply { moveTo(x, y) }
    return dispatch(path, durationMs = 1L)
  }

  /** 从 (x1, y1) 划到 (x2, y2)。 */
  fun swipe(x1: Float, y1: Float, x2: Float, y2: Float, durationMs: Long): Boolean {
    val path = Path().apply {
      moveTo(x1, y1)
      lineTo(x2, y2)
    }
    return dispatch(path, durationMs)
  }

  private fun dispatch(path: Path, durationMs: Long): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return false
    val stroke = GestureDescription.StrokeDescription(path, 0L, durationMs.coerceAtLeast(1L))
    val gesture = GestureDescription.Builder().addStroke(stroke).build()
    return dispatchGesture(gesture, null, null)
  }
}
