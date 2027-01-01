cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "camera_capture.cpp"
  "desktop_capture.cpp"
  "gpu_telemetry.cpp"
  "h264_encoder.cpp"
  "h264_decoder.cpp"
  "aac_encoder.cpp"
  "aac_decoder.cpp"
  "mesh_platform_handler.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
# mmdevapi.lib: Core Audio 端点音量；wbemuuid.lib: WMI 内置面板亮度；ole32/oleaut32.lib: COM 与 OLE 自动化；
# dxva2.lib: DDC/CI 外接屏亮度（VESA MCCS）；advapi32.lib: 注册表自启动项读写；
# iphlpapi.lib: IP Helper 网络接口字节计数（上下行速率）；user32.lib: 活动显示器枚举与分辨率；
# d3d11/dxgi: 桌面复制（Desktop Duplication）采集；windowscodecs: WIC JPEG 编码；
# mfplat/mfreadwrite/mfuuid + mf: Media Foundation 摄像头采集（SourceReader / MFEnumDeviceSources）；
# crypt32.lib: DPAPI（CryptProtectData / CryptUnprotectData）加密落盘中继令牌；
# wmcodecdspuuid.lib: H.264 编码 / 解码器 MFT 的 CLSID（CLSID_CMSH264EncoderMFT /
# CLSID_CMSH264DecoderMFT）。
target_link_libraries(${BINARY_NAME} PRIVATE "mmdevapi.lib" "wbemuuid.lib" "ole32.lib" "oleaut32.lib" "dxva2.lib" "advapi32.lib" "powrprof.lib" "iphlpapi.lib" "user32.lib" "d3d11.lib" "dxgi.lib" "windowscodecs.lib" "mfplat.lib" "mf.lib" "mfreadwrite.lib" "mfuuid.lib" "crypt32.lib" "pdh.lib" "shell32.lib" "wmcodecdspuuid.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
