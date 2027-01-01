// 托盘与主窗口的共享状态（header-only）。
//
// 为什么要单独一个头：托盘图标住在 `mesh_platform_handler.cpp` 的原生桥里，
// 而「关闭窗口」这件事由 `win32_window.cpp` 的窗口过程决定，两边分属不同编译单元，
// 又不能互相 include（会把整块 WMI/WASAPI 代码拖进 runner 核心）。
// 这里只放两个进程级布尔旗标，语义清晰、零依赖。
#ifndef RUNNER_TRAY_BRIDGE_H_
#define RUNNER_TRAY_BRIDGE_H_

namespace mesh_tray {

/// 托盘图标是否真的加成功过（`NIM_ADD` 回 true 才置位）。
///
/// 只有它为 true 时「关闭窗口 = 隐藏到托盘」才安全：否则用户关掉窗口后
/// 既没托盘图标也没有界面，进程变成一个关不掉的幽灵。
inline bool& tray_available() {
  static bool available = false;
  return available;
}

/// 关闭窗口时是否隐藏到托盘而不是退出。托盘右键「退出」会先把它置 false
/// 再补发一次 WM_CLOSE，让同一条退出路径自然走完（不需要跨文件的退出回调）。
inline bool& close_to_tray() {
  static bool enabled = true;
  return enabled;
}

}  // namespace mesh_tray

#endif  // RUNNER_TRAY_BRIDGE_H_
