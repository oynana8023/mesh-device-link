import 'dart:async';
import 'dart:typed_data';

import 'package:ds_protocol/ds_protocol.dart';

/// 一条入站码流帧：编码后载荷及其信封序号与可选媒体元数据。
///
/// [seq] 为通道帧头内的单调序号；拿不到序号（桩或非信封通道）时为 null，
/// 丢包统计据此回落，不臆造缺口。
///
/// 视频帧附带 [videoCodec] / [keyFrame] / [timestampMs]；音频帧与桩通道
/// 不填这些字段，保持 null，回放侧按 null 回落，不臆造媒体信息。
class StreamFramePacket {
  const StreamFramePacket({
    required this.payload,
    this.seq,
    this.videoCodec,
    this.keyFrame,
    this.timestampMs,
  });

  /// 编码后载荷（不含信令与帧头）。
  final Uint8List payload;

  /// 帧序号；未知为 null。
  final int? seq;

  /// 视频编码格式；音频帧或未知为 null。
  final VideoEncoding? videoCodec;

  /// 是否关键帧（I 帧 / 同步帧）；非视频帧或未知为 null。
  final bool? keyFrame;

  /// 采集时间戳（Unix 毫秒）；未知为 null。
  final int? timestampMs;
}

/// 实时音视频流通道抽象。
///
/// 与现有 JSON 信令通道分离：串流帧走二进制低延迟通道，不复用 16 KiB
/// 文本帧信封。实现侧负责握手建链、断线重连与码率缓冲；协议层只定义契约。
///
/// 平台真实实现（WebSocket / UDP / RTP / 原生媒体通道）在侧车落地；
/// 测试可注入桩实现。
abstract class StreamChannel {
  /// 通道是否已打开并可收发。
  bool get isOpen;

  /// 收到的对端码流帧（编码后数据，不含信令）。
  Stream<Uint8List> get inbound;

  /// 收到的对端码流帧及信封序号；默认空出口，桩 / 非信封通道可不覆盖。
  Stream<StreamFramePacket> get inboundPackets => const Stream.empty();

  /// 建立通道。
  Future<void> open();

  /// 发送一帧本机码流数据。通道未打开时静默丢弃并返回。
  Future<void> send(Uint8List frame);

  /// 关闭通道并释放订阅。
  Future<void> close();
}

/// 外设串流会话控制器：管理一条会话的状态机与参数。
///
/// 合法流转：`idle → negotiating → active`；任一阶段可进入 `stopped` /
/// `error`。终态后重新发起由上层新建控制器。非法转移被忽略，不抛异常，
/// 避免串流抖动把业务页面打崩。
class PeripheralStreamController {
  PeripheralStreamSession _session;

  PeripheralStreamController({
    required PeripheralRole role,
    required PeripheralStreamDirection direction,
    AudioStreamSpec? spec,
    VideoStreamSpec? videoSpec,
    String? peerId,
    String? sessionId,
    bool inbound = false,
  }) : _session = PeripheralStreamSession(
          sessionId: sessionId ?? 'ps-${DateTime.now().microsecondsSinceEpoch}',
          role: role,
          direction: direction,
          state: PeripheralStreamState.idle,
          consent:
              inbound ? PeripheralConsent.pending : PeripheralConsent.accepted,
          spec: spec,
          videoSpec: videoSpec,
          peerId: peerId,
          startedAt: null,
        );

  /// 当前会话快照。
  PeripheralStreamSession get session => _session;

  /// 当前会话状态。
  PeripheralStreamState get state => _session.state;

  bool get isActive => _session.isActive;

  /// 回填最近链路质量采样；null 清空。
  void updateQuality(StreamQualityStats? quality) {
    _session = _session.copyWith(quality: quality);
  }

  /// 链路断线：进入重连中，累计重连次数并记录断线时间。
  ///
  /// 仅在线会话（active / reconnecting）可进入重连；终态与空闲态忽略。
  void reconnect() {
    if (_session.state != PeripheralStreamState.active &&
        _session.state != PeripheralStreamState.reconnecting) {
      return;
    }
    _session = _session.copyWith(
      state: PeripheralStreamState.reconnecting,
      reconnectAttempts: _session.reconnectAttempts + 1,
      lastDisconnectedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 链路恢复：回到在线，重连计数归零、清断线时间。
  ///
  /// 仅 [reconnecting] 态可恢复到 [active]；其余状态忽略。
  void restore() {
    if (_session.state != PeripheralStreamState.reconnecting) return;
    _session = _session.copyWith(
      state: PeripheralStreamState.active,
      reconnectAttempts: 0,
      lastDisconnectedAt: null,
    );
  }

  /// 判死后的人工重试：error → reconnecting，重连计数归零。
  ///
  /// 自动恢复到上限会落 error（终态不再自动翻回，避免骗人），
  /// 但用户点「立即重试」时必须给一条合法的回去的路，否则按钮毫无作用。
  /// 仅 error 态生效，其余状态忽略。
  void reviveForRetry() {
    if (_session.state != PeripheralStreamState.error) return;
    _session = _session.copyWith(
      state: PeripheralStreamState.reconnecting,
      reconnectAttempts: 0,
      lastDisconnectedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 进入协商中（idle → negotiating）。
  void negotiate() {
    if (_session.state != PeripheralStreamState.idle) return;
    _session = _session.copyWith(
      state: PeripheralStreamState.negotiating,
      startedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 协商完成、码流开始（negotiating → active）。
  void activate() {
    if (_session.state != PeripheralStreamState.negotiating) return;
    _session = _session.copyWith(state: PeripheralStreamState.active);
  }

  /// 停止会话（→ stopped）。[reason] 为可读终止原因，可空。
  /// 终态（stopped / error）不可再被翻转。
  void stop([String? reason]) {
    if (_session.state == PeripheralStreamState.stopped ||
        _session.state == PeripheralStreamState.error) {
      return;
    }
    _session = _session.copyWith(
      state: PeripheralStreamState.stopped,
      errorMessage: reason,
    );
  }

  /// 会话失败（→ error），记录错误信息。
  void fail(String message) {
    if (_session.state == PeripheralStreamState.stopped) return;
    _session = _session.copyWith(
      state: PeripheralStreamState.error,
      errorMessage: message,
    );
  }

  /// 入站会话被本地同意：接纳并进入协商（真实采集 / 播放由侧车激活）。
  void acceptInbound() {
    if (_session.consent != PeripheralConsent.pending) return;
    _session = _session.copyWith(
      consent: PeripheralConsent.accepted,
      state: PeripheralStreamState.negotiating,
      startedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 入站会话被本地拒绝：落 rejected + stopped 终态。
  void rejectInbound([String? reason]) {
    if (_session.consent == PeripheralConsent.rejected) return;
    _session = _session.copyWith(
      consent: PeripheralConsent.rejected,
      state: PeripheralStreamState.stopped,
      errorMessage: reason,
    );
  }
}
