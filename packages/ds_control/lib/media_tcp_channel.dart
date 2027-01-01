import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_protocol/ds_protocol.dart';

import 'binary_stream_channel.dart';
import 'peripheral_stream.dart';

/// 独立 TCP 媒体通道。
///
/// 与信令 JSON 帧链路（37022）隔离：媒体码流走单独的 TCP 连接（默认 37023），
/// 不在信令帧里混入二进制载荷。成帧 / 拆帧复用 [BinaryStreamChannel] 的
/// 音视频信封（自带魔数与长度前缀，粘包 / 半包由解码器处理）。
///
/// 客户端主动连出；服务端绑定端口后即返回通道，首个连接异步到达后再接入。
/// 连接到达前的出站帧静默丢弃。采集、编码、解码、回放仍由平台侧车承接，
/// 通道层不伪造可运行媒体管线。
class MediaTcpChannel implements StreamChannel, VideoCodecTunable {
  MediaTcpChannel._({
    required this.kind,
    required this.audioCodec,
    required VideoEncoding videoCodec,
    this.server,
    this.ownedServer = false,
  }) : binary = BinaryStreamChannel(
          kind: kind,
          codec: audioCodec,
          videoCodec: videoCodec,
        );

  /// 信封类型：音频帧 / 视频帧。
  final StreamFrameKind kind;

  /// 出站音频载荷的编码格式。
  final AudioEncoding audioCodec;

  /// 出站视频载荷的编码格式（实际成帧用的是 [binary] 里的那一份）。
  VideoEncoding get videoCodec => binary.videoCodec;

  @override
  void setOutboundVideoCodec(VideoEncoding codec) {
    binary.setOutboundVideoCodec(codec);
  }

  /// 二进制成帧 / 拆帧通道。
  final BinaryStreamChannel binary;

  /// 已接入的媒体 socket；服务端为首个被接受的连接。
  Socket? socket;

  /// 服务端监听套接字；客户端模式为 null。
  ServerSocket? server;

  /// [server] 是否为本通道独占绑定（true 时关闭通道一并释放监听套接字）；
  /// 复用外部常驻 server 为 false，由仓库统一释放。
  final bool ownedServer;

  StreamSubscription<Socket>? _serverSub;

  /// 出站写出口；socket 接入前为 null，出站静默丢弃。
  void Function(Uint8List)? _writer;

  /// 客户端模式：主动连到对端媒体端口。
  static Future<MediaTcpChannel> connect({
    required String host,
    required int port,
    required StreamFrameKind kind,
    AudioEncoding audioCodec = AudioEncoding.pcm16,
    VideoEncoding videoCodec = VideoEncoding.h264,
  }) async {
    final socket = await Socket.connect(host, port);
    final channel = MediaTcpChannel._(
      kind: kind,
      audioCodec: audioCodec,
      videoCodec: videoCodec,
    );
    channel._attachSocket(socket);
    return channel;
  }

  /// 服务端模式：在媒体端口监听并接受首个连接（独占绑定）。
  static Future<MediaTcpChannel> listen({
    required int port,
    required StreamFrameKind kind,
    AudioEncoding audioCodec = AudioEncoding.pcm16,
    VideoEncoding videoCodec = VideoEncoding.h264,
  }) async {
    final server = await ServerSocket.bind(
      InternetAddress.anyIPv4,
      port,
      shared: true,
    );
    final channel = MediaTcpChannel._(
      kind: kind,
      audioCodec: audioCodec,
      videoCodec: videoCodec,
      server: server,
      ownedServer: true,
    );
    channel._bindServer(server);
    return channel;
  }

  /// 复用外部常驻监听套接字接受首个连接。
  ///
  /// 供仓库在媒体端口常驻一个 [ServerSocket]，避免每条会话重复绑定端口；
  /// 本通道不自行订阅 server，入站连接由仓库统一 accept 后经
  /// [attachInboundSocket] 分派接入，保证同一监听套接字只被订阅一次。
  static MediaTcpChannel fromServer(
    ServerSocket server, {
    required StreamFrameKind kind,
    AudioEncoding audioCodec = AudioEncoding.pcm16,
    VideoEncoding videoCodec = VideoEncoding.h264,
  }) {
    return MediaTcpChannel._(
      kind: kind,
      audioCodec: audioCodec,
      videoCodec: videoCodec,
      server: server,
      ownedServer: false,
    );
  }

  /// 服务端统一分派：把 accept 到的入站 socket 接入本通道。
  void attachInboundSocket(Socket socket) => _attachSocket(socket);

  void _bindServer(ServerSocket server) {
    _serverSub = server.listen(_attachSocket);
  }

  void _attachSocket(Socket socket) {
    final old = this.socket;
    if (old != null && old != socket) old.close();
    this.socket = socket;
    _writer = socket.add;
    binary.attachInbound(socket.asBroadcastStream());
  }

  @override
  bool get isOpen => binary.isOpen;

  @override
  Stream<Uint8List> get inbound => binary.inbound;

  @override
  Stream<StreamFramePacket> get inboundPackets => binary.inboundPackets;

  @override
  Future<void> open() async {
    await binary.open();
  }

  @override
  Future<void> send(Uint8List frame) async {
    final writer = _writer;
    if (writer == null || frame.isEmpty) return;
    // 复用二进制信封成帧；写出到已接入的 socket。
    writer(binary.encodeForSend(frame));
  }

  @override
  Future<void> close() async {
    await binary.close();
    await _serverSub?.cancel();
    await socket?.close();
    if (ownedServer) await server?.close();
    socket = null;
    server = null;
    _writer = null;
  }
}
