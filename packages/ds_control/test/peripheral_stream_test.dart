import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  group('PeripheralStreamController 状态机', () {
    test('合法流转 idle → negotiating → active', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.source,
      );
      expect(c.state, PeripheralStreamState.idle);

      c.negotiate();
      expect(c.state, PeripheralStreamState.negotiating);

      c.activate();
      expect(c.state, PeripheralStreamState.active);
      expect(c.isActive, true);
    });

    test('未协商直接激活被忽略，保持 idle', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.sink,
      );
      c.activate();
      expect(c.state, PeripheralStreamState.idle);
    });

    test('停止后为终态，再次协商不生效', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
      );
      c.negotiate();
      c.stop('对端离开');
      expect(c.state, PeripheralStreamState.stopped);
      expect(c.session.errorMessage, '对端离开');

      c.negotiate();
      expect(c.state, PeripheralStreamState.stopped);
    });

    test('失败进入 error 并记录错误信息', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.sink,
      );
      c.negotiate();
      c.fail('音频设备被占用');
      expect(c.state, PeripheralStreamState.error);
      expect(c.session.errorMessage, '音频设备被占用');
    });

    test('error 态再停止不覆盖错误信息', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.radio,
        direction: PeripheralStreamDirection.source,
      );
      c.fail('初始化失败');
      c.stop();
      expect(c.state, PeripheralStreamState.error);
      expect(c.session.errorMessage, '初始化失败');
    });

    test('断线累计重连次数，恢复后归零；仅 reconnecting 可恢复', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.source,
      );
      c.negotiate();
      c.activate();

      c.reconnect();
      expect(c.state, PeripheralStreamState.reconnecting);
      expect(c.session.reconnectAttempts, 1);
      expect(c.session.lastDisconnectedAt, isNotNull);

      c.reconnect();
      expect(c.session.reconnectAttempts, 2);

      c.restore();
      expect(c.state, PeripheralStreamState.active);
      expect(c.session.reconnectAttempts, 0);
      expect(c.session.lastDisconnectedAt, isNull);
    });

    test('判死后的人工重试能把 error 拉回重连态', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.sink,
      );
      c.negotiate();
      c.activate();
      c.reconnect();
      c.reconnect();
      c.fail('已重试 3 次仍连不上对端采集，停止自动恢复');
      expect(c.state, PeripheralStreamState.error);

      c.reviveForRetry();
      expect(c.state, PeripheralStreamState.reconnecting);
      expect(c.session.reconnectAttempts, 0);
      expect(c.session.lastDisconnectedAt, isNotNull);

      // 回来之后仍然要真恢复才能算在线。
      c.restore();
      expect(c.state, PeripheralStreamState.active);
    });

    test('非 error 态调 reviveForRetry 不改变状态（不会把 active 打回重连）', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.sink,
      );
      c.negotiate();
      c.activate();
      c.reviveForRetry();
      expect(c.state, PeripheralStreamState.active);

      c.stop('用户停止');
      c.reviveForRetry();
      expect(c.state, PeripheralStreamState.stopped);
    });

    test('终态会话不被重连 / 恢复翻转', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
      );
      c.negotiate();
      c.stop('对端离开');
      c.reconnect();
      expect(c.state, PeripheralStreamState.stopped);
      c.restore();
      expect(c.state, PeripheralStreamState.stopped);
    });

    test('非重连态调 restore 不翻转状态', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.sink,
      );
      c.restore();
      expect(c.state, PeripheralStreamState.idle);
    });

    test('停止终态再失败不翻转、不覆盖终止原因', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.radio,
        direction: PeripheralStreamDirection.source,
      );
      c.stop('用户停止');
      c.fail('设备被占用');
      expect(c.state, PeripheralStreamState.stopped);
      expect(c.session.errorMessage, '用户停止');
    });

    test('拒绝入站后再次同意不翻回 accepted', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
        inbound: true,
      );
      c.rejectInbound('用户拒绝');
      c.acceptInbound();
      expect(c.session.consent, PeripheralConsent.rejected);
      expect(c.session.state, PeripheralStreamState.stopped);
    });

    test('协商与激活重复调用不二次刷写状态', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.sink,
      );
      c.negotiate();
      final startedAt = c.session.startedAt;
      c.negotiate(); // 重复协商被忽略，起始时间不被二次刷新
      expect(c.session.startedAt, startedAt);
      c.activate();
      c.activate(); // 重复激活被忽略
      expect(c.state, PeripheralStreamState.active);
    });
  });

  group('AudioStreamSpec 序列化与兜底', () {
    test('默认值与往返一致', () {
      const spec = AudioStreamSpec();
      final restored = AudioStreamSpec.fromJson(spec.toJson());
      expect(restored.sampleRate, 44100);
      expect(restored.channels, 1);
      expect(restored.bitDepth, 16);
      expect(restored.encoding, AudioEncoding.pcm16);
      expect(restored.bytesPerSample, 2);
    });

    test('脏编码回落 pcm16，越界采样率被 clamp', () {
      final spec = AudioStreamSpec.fromJson({
        'sampleRate': 999999,
        'channels': 9,
        'bitDepth': 128,
        'encoding': 'unknown',
        'targetBufferMs': 5000,
      });
      expect(spec.sampleRate, 192000);
      expect(spec.channels, 2);
      expect(spec.bitDepth, 32);
      expect(spec.encoding, AudioEncoding.pcm16);
      expect(spec.targetBufferMs, 1000);
    });

    test('会话 JSON 缺字段回落默认值，不抛异常', () {
      final session = PeripheralStreamSession.fromJson(const {});
      expect(session.sessionId, '');
      expect(session.role, PeripheralRole.speaker);
      expect(session.direction, PeripheralStreamDirection.sink);
      expect(session.state, PeripheralStreamState.idle);
      expect(session.spec, isNull);
      expect(session.videoSpec, isNull);
    });
  });

  group('VideoStreamSpec 序列化与兜底', () {
    test('默认值与往返一致', () {
      const spec = VideoStreamSpec();
      final restored = VideoStreamSpec.fromJson(spec.toJson());
      expect(restored.width, 1280);
      expect(restored.height, 720);
      expect(restored.fps, 30);
      expect(restored.encoding, VideoEncoding.h264);
      expect(restored.bitrateKbps, 2000);
      expect(restored.pixels, 1280 * 720);
    });

    test('脏编码回落 h264，越界分辨率 / 帧率 / 码率被 clamp', () {
      final spec = VideoStreamSpec.fromJson({
        'width': 99999,
        'height': 0,
        'fps': 1000,
        'encoding': 'unknown',
        'bitrateKbps': 999999,
      });
      expect(spec.width, 4096);
      expect(spec.height, 16);
      expect(spec.fps, 120);
      expect(spec.encoding, VideoEncoding.h264);
      expect(spec.bitrateKbps, 20000);
    });

    test('会话携带视频规范 JSON 往返一致', () {
      const session = PeripheralStreamSession(
        sessionId: 'cam-1',
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
        videoSpec: VideoStreamSpec(width: 960, height: 540, fps: 25),
      );
      final restored = PeripheralStreamSession.fromJson(session.toJson());
      expect(restored.videoSpec?.width, 960);
      expect(restored.videoSpec?.height, 540);
      expect(restored.videoSpec?.fps, 25);
      expect(restored.videoSpec?.encoding, VideoEncoding.h264);
    });
  });

  group('入站会话接纳决策', () {
    test('出站默认 accepted，入站初始 pending', () {
      final outbound = PeripheralStreamController(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
      );
      final inbound = PeripheralStreamController(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        inbound: true,
      );
      expect(outbound.session.consent, PeripheralConsent.accepted);
      expect(inbound.session.consent, PeripheralConsent.pending);
      expect(inbound.session.isPending, true);
    });

    test('同意入站：accepted 并进入协商', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
        inbound: true,
      );
      c.acceptInbound();
      expect(c.session.consent, PeripheralConsent.accepted);
      expect(c.session.state, PeripheralStreamState.negotiating);
    });

    test('拒绝入站：rejected + stopped，重复拒绝不覆盖原因', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.sink,
        inbound: true,
      );
      c.rejectInbound('用户拒绝');
      expect(c.session.consent, PeripheralConsent.rejected);
      expect(c.session.state, PeripheralStreamState.stopped);
      expect(c.session.errorMessage, '用户拒绝');
      c.rejectInbound('再次拒绝');
      expect(c.session.errorMessage, '用户拒绝');
    });

    test('入站会话 consent JSON 往返一致', () {
      const session = PeripheralStreamSession(
        sessionId: 'in-1',
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        consent: PeripheralConsent.pending,
      );
      final restored = PeripheralStreamSession.fromJson(session.toJson());
      expect(restored.consent, PeripheralConsent.pending);
    });
  });

  group('会话重连恢复与质量回填', () {
    test('在线断线进入重连，恢复后回到在线并归零计数', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
      );
      c.negotiate();
      c.activate();
      expect(c.state, PeripheralStreamState.active);

      c.reconnect();
      expect(c.state, PeripheralStreamState.reconnecting);
      expect(c.session.reconnectAttempts, 1);
      expect(c.session.lastDisconnectedAt, isNotNull);

      c.reconnect();
      expect(c.session.reconnectAttempts, 2);

      c.restore();
      expect(c.state, PeripheralStreamState.active);
      expect(c.session.reconnectAttempts, 0);
      expect(c.session.lastDisconnectedAt, isNull);
    });

    test('非在线会话 reconnect 被忽略，终态不可重连', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
      );
      c.reconnect();
      expect(c.state, PeripheralStreamState.idle);

      c.negotiate();
      c.stop('结束');
      c.reconnect();
      expect(c.state, PeripheralStreamState.stopped);
    });

    test('updateQuality 回填会话质量采样', () {
      final c = PeripheralStreamController(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.sink,
      );
      c.updateQuality(const StreamQualityStats(fps: 20, jitterMs: 9));
      expect(c.session.quality?.fps, 20);
      c.updateQuality(null);
      expect(c.session.quality, isNull);
    });
  });
}
