#pragma once

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>
#include <audioclient.h>
#include <endpointvolume.h>
#include <functional>
#include <atomic>
#include <chrono>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

#include "aec_core.h"
#include "audio_format_convert.h"
#include "audio_pcm_ring.h"
#include "gpu_telemetry.h"
#include "aac_decoder.h"
#include "aac_encoder.h"
#include "h264_decoder.h"

/// 音频转换状态沿用可移植实现，桌面侧车与 CI 算法测试共用同一份代码。
using AudioConvertState = mesh_audio::AudioConvertState;

/// Windows 原生侧车：经 MethodChannel 与 Dart 侧互通。
///
/// 采集读数全部来自 Win32 真实系统 API；读不到的指标不回传伪造值。
/// 通道名与 Android 侧、Dart 采集器保持一致：`com.devicemesh/control`。
class MeshPlatformHandler {
 public:
  explicit MeshPlatformHandler(flutter::FlutterEngine* engine);
  ~MeshPlatformHandler();

  MeshPlatformHandler(const MeshPlatformHandler&) = delete;
  MeshPlatformHandler& operator=(const MeshPlatformHandler&) = delete;

 private:
  std::unique_ptr<flutter::MethodChannel<>> channel_;

  // CPU 两次采样基线，用于计算两次调用间的占用百分比。
  std::mutex cpu_mutex_;
  long long last_cpu_total_ = 0;
  long long last_cpu_idle_ = 0;

  // GPU 实时指标：PDH GPU Engine 计数器（跨厂商）与 NVML（NVIDIA 温度/功耗）互补。
  mesh_gpu::GpuTelemetry gpu_telemetry_;

  // 网络两次采样基线，用于计算两次调用间的上下行速率（KB/s）。
  std::mutex net_mutex_;
  long long last_in_octets_ = 0;
  long long last_out_octets_ = 0;
  std::chrono::steady_clock::time_point last_net_time_;

  // WASAPI 渲染回放：默认渲染端点的音频客户端与渲染客户端惰性初始化；
  // 端点格式回放侧做转换，不要求对端送端点原生格式。
  std::mutex audio_mutex_;
  IAudioClient* audio_client_ = nullptr;
  IAudioRenderClient* audio_render_ = nullptr;
  WAVEFORMATEX* audio_format_ = nullptr;
  bool audio_ready_ = false;
  /// 回放转换状态：输入为对端 PCM16（会话协商规格），输出为端点混音格式。
  AudioConvertState render_convert_;
  /// 当前回放侧使用的对端规格（采样率 / 声道）；变化时重置转换状态。
  int render_spec_rate_ = 0;
  int render_spec_channels_ = 0;
  /// 指定渲染端点 ID；空串表示跟随系统默认端点。对端改选音响时写入，
  /// 下一次初始化（或立刻重建渲染器）即落到新端点。
  /// 单独一把锁：初始化路径已在 render_init_mutex_ 内，不能再抢 audio_mutex_，
  /// 否则与 audio_mutex_ → render_init_mutex_ 的层级反序，存在死锁风险。
  std::mutex audio_device_mutex_;
  std::string audio_device_id_;

  // WASAPI loopback 采集：采集默认渲染端点的回环声（系统回放声），后台线程
  // 读包经 `onAudioFrame` 回传 Dart；与回放资源独立管理，互不释放。
  std::mutex capture_mutex_;
  std::thread capture_thread_;
  std::atomic<bool> capture_running_{false};
  /// 本次采集是否麦克风（true）而非系统回环（false）：只有麦克风才做 AEC。
  std::atomic<bool> capture_is_mic_{false};
  IAudioClient* capture_client_ = nullptr;
  IAudioCaptureClient* audio_capture_ = nullptr;
  WAVEFORMATEX* capture_format_ = nullptr;
  /// 采集转换状态：输入为端点混音格式，输出为会话协商规格（PCM16）。
  AudioConvertState capture_convert_;

  // —— 软件回声消除（Windows 没有系统级 AEC，只能自己消）——
  // 参考信号 = 本机正在外放的远端音频；麦克风采集里减掉「扬声器漏回去」的部分。
  // 只在这一路是麦克风采集、目标单声道、且参考与本路同采样率时启用；
  // 条件不满足就如实跳过（诊断探针写明原因），绝不假装消过。
  std::mutex aec_mutex_;
  mesh_aec::EchoCanceller aec_;
  /// 远端音频单声道历史（float，aec_ref_rate_ 采样率），供按延迟取窗。
  std::vector<float> aec_ref_history_;
  /// 环形写指针与已填量；容量按采样率算 0.5 秒。
  size_t aec_ref_write_ = 0;
  size_t aec_ref_filled_ = 0;
  int aec_ref_rate_ = 0;
  /// 取窗延迟：扬声器到麦克风的声学延迟 + 渲染缓冲，默认 30ms。
  std::atomic<int> aec_delay_ms_{30};
  std::atomic<bool> aec_enabled_{true};
  /// 最近一次 AEC 启用判定与实测 ERLE（进诊断 / 回读，不编数）。
  std::string aec_skip_reason_;
  std::atomic<float> aec_last_erle_db_{0.0f};

  /// 把远端 PCM16 帧（src 规格）转单声道 float 追加进参考历史。
  void AppendAecReference(const std::vector<BYTE>& pcm, int src_rate,
                          int src_channels);
  /// 取 n 个「与当前麦克风样本对齐」的参考样本；不可用时返回 false。
  bool ReadAecWindow(int target_rate, int n, std::vector<float>& out);
  /// 对一段已转换好的 PCM16 采集数据做消回声；条件不满足则原样返回并记原因。
  void ApplyEchoCancellationIfDue(bool is_mic, std::vector<BYTE>& pcm);

  /// 入站 H.264 解码（Media Foundation）：Annex-B 进，JPEG 出，交 Dart 的
  /// `Image.memory` 渲染。惰性创建，几帧解不出来就 Stop 掉重来，不常驻占资源。
  std::mutex h264_decode_mutex_;
  std::unique_ptr<mesh_video::H264Decoder> h264_decoder_;
  /// 最近一次解码失败原因（进诊断 / 回执，不吞）。
  std::string h264_decode_error_;

  /// 出站 AAC 编码：一条会话在跑时只有一个采样率 / 声道组合，参数变了就重启；
  /// 编码器自己攒 PCM 帧，没凑满时返回空（上层照常发下一段）。
  std::mutex aac_mutex_;
  std::unique_ptr<mesh_audio::AacEncoder> aac_encoder_;
  int aac_encoder_rate_ = 0;
  int aac_encoder_channels_ = 0;
  std::string aac_encode_error_;
  /// 入站 AAC 解码：ADTS 进、PCM16 出；ADTS 头里参数一变解码器自己重建。
  std::unique_ptr<mesh_audio::AacDecoder> aac_decoder_;
  std::string aac_decode_error_;

  // 渲染恒定速率线程：网络线程只往环形缓冲里塞，渲染线程按引擎剩余空间匀速抽，
  // 抽空处补静音。没有这一层，一包一写会在两包之间把缓冲抽干（断续 / 爆音）。
  /// 渲染端点初始化互斥：peripheralStart 预热与首帧写入可能并发，避免重复
  /// Initialize 同一个 client（外层层级固定为 audio_mutex_ → render_init_mutex_）。
  std::mutex render_init_mutex_;
  std::mutex render_ring_mutex_;
  mesh_audio::PcmRing render_ring_;
  std::thread render_thread_;
  std::atomic<bool> render_running_{false};

  /// 渲染线程主循环：按 padding 抽数据，空则补静音；引擎失效即退出。
  void RenderLoop();

  // —— 剪贴板双向同步 ——
  // 监听线程：轮询剪贴板序列号，变化时读文本经 `onClipboardChanged` 回传 Dart。
  // 用序列号轮询而不是 WM_CLIPBOARDUPDATE：本侧车没有自己的窗口，挂隐藏窗口
  // 只为一个通知不值当；序列号是内核维护的版本号，轮询开销只有一次系统调用。
  std::thread clipboard_thread_;
  std::atomic<bool> clipboard_running_{false};
  /// 最近一次已知的剪贴板序列号；自己写入后同步更新，避免回环重复推送。
  std::atomic<uint32_t> clipboard_seq_{0};
  void ClipboardLoop();
  void StopClipboardWatch();

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableValue ReadTelemetry();
  // 网络两次采样差值换算上下行速率（KB/s）；首次无基线不上报。
  flutter::EncodableMap NetworkThroughput();
  flutter::EncodableValue ReadBluetooth();
  flutter::EncodableValue ReadHardwareInfo();

  // 诊断：原生环境补充信息（系统版本 / 处理器架构），供诊断快照回填。
  flutter::EncodableValue ReadDiagnosticEnv();
  // 诊断：把日志文本写到临时目录，回传窄串路径；失败返回 false。
  bool ExportDiagnosticLog(const std::string& text, std::string& out_path);

  // 写入本机剪贴板（CF_UNICODETEXT）；成功返回 true。
  bool WriteClipboard(const std::string& utf8);
  // 启停剪贴板监听线程；重复调用安全。
  void StartClipboardWatch();
  bool ClipboardWatchRunning() const { return clipboard_running_.load(); }

  // —— 系统音量变化监听（Core Audio 回调）——
  // 用户在混音器 / 音量键 / 其它播放器里改音量时系统直接回调，
  // 端到端同步不必等 5s 周期采集。注册失败如实留空，不假装在听。
  IAudioEndpointVolume* volume_endpoint_ = nullptr;
  IAudioEndpointVolumeCallback* volume_sink_ = nullptr;
  std::atomic<long long> volume_last_emit_ms_{0};
  std::atomic<bool> volume_watch_attempted_{false};
  /// 注册音量回调；重复调用安全，失败只尝试一次（无音频端点时别每轮重试）。
  bool EnsureVolumeWatch();
  void StopVolumeWatch();
  /// 回调入口：按 120ms 节流后把 0–100 的音量推给 Dart。
  void OnSystemVolumeChanged(double scalar);

  // 写/删 HKCU Run 自启动注册表项；失败回填 message 并返回 false。
  bool SetAutoStart(bool enabled, std::string& message);

  // 确保渲染客户端已初始化；失败回填 message 并返回 false。
  bool EnsureAudioRenderer(std::string& message);
  /// 写入一帧对端 PCM16 到默认渲染端点：按 [spec_rate] / [spec_channels]
  /// 声明输入规格，内部转换为端点混音格式后再写；空帧 / 失败返回 false。
  bool PlayAudioFrame(const flutter::EncodableValue& payload, int spec_rate,
                      int spec_channels, std::string& message);
  // 释放 WASAPI 渲染资源；重复调用安全。
  void ReleaseAudioRenderer();

  /// 启动采集线程；source 为 "mic" 时采物理麦克风（eCapture），其余采
  /// 渲染端点 loopback 系统回放声；[spec_rate] / [spec_channels] 为会话协商规格，采集侧按它
  /// 转换采样率与声道数（0 表示未协商，按 44100 / 单声道处理）。
  bool StartAudioCapture(const std::string& source, int spec_rate,
                         int spec_channels, std::string& message);
  // 停止采集线程并释放采集资源；重复调用安全。
  void StopAudioCapture();
  // 采集线程主循环：读包 → 组 PCM 字节列表 → 经 onAudioFrame 回传 Dart。
  void CaptureLoop();
};
