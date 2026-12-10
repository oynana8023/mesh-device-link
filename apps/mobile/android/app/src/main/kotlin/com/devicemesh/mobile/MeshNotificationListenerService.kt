package com.devicemesh.mobile

import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/// 通知读取监听服务（只读）。
///
/// 系统授权路径：设置 → 通知 → 通知使用权；未授权时 [MainActivity] 侧
/// [MeshNotificationListenerService.isAccessEnabled] 返回 false，拉取到空列表，
/// 不伪造通知条目。服务仅读取活跃通知，不提供回复 / 清除入口。
class MeshNotificationListenerService : NotificationListenerService() {

    companion object {
        /// 最近一次已连接的服务实例；进程内供 Activity 主动拉取通知。
        @Volatile
        var instance: MeshNotificationListenerService? = null
            private set
    }

    override fun onListenerConnected() {
        super.onListenerConnected()
        instance = this
    }

    override fun onListenerDisconnected() {
        instance = null
        super.onListenerDisconnected()
    }

    /// 当前活跃通知；服务未连接时返回空列表。
    fun activeNotifications(): List<StatusBarNotification> =
        instance?.activeNotifications?.toList() ?: emptyList()
}
