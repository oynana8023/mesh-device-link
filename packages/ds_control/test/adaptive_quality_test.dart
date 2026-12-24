import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

StreamQualityStats _stats({double loss = 0, double jitter = 0}) =>
    StreamQualityStats(packetLoss: loss, jitterMs: jitter);

void main() {
  group('自适应档位建议', () {
    test('poor：从均衡档降一档到低码率', () {
      final rec = recommendAdaptive(_stats(loss: 0.1), StreamTier.medium);
      expect(rec.action, AdaptAction.downgrade);
      expect(rec.targetTier, StreamTier.low);
      expect(rec.reason, isNotEmpty);
      expect(rec.reason, contains('丢包'));
    });

    test('poor：已是最低档则保持低码率', () {
      final rec = recommendAdaptive(_stats(jitter: 100), StreamTier.low);
      expect(rec.action, AdaptAction.keep);
      expect(rec.targetTier, StreamTier.low);
      expect(rec.reason, isNotEmpty);
    });

    test('fair：维持当前档', () {
      final rec = recommendAdaptive(_stats(loss: 0.02), StreamTier.medium);
      expect(rec.action, AdaptAction.keep);
      expect(rec.targetTier, StreamTier.medium);
      expect(rec.reason, isNotEmpty);
    });

    test('good：从均衡档升一档到高码率', () {
      final rec = recommendAdaptive(_stats(), StreamTier.medium);
      expect(rec.action, AdaptAction.upgrade);
      expect(rec.targetTier, StreamTier.high);
      expect(rec.reason, isNotEmpty);
    });

    test('good：已是最高档则保持', () {
      final rec = recommendAdaptive(_stats(), StreamTier.high);
      expect(rec.action, AdaptAction.keep);
      expect(rec.targetTier, StreamTier.high);
      expect(rec.reason, isNotEmpty);
    });

    test('建议目标参数随档位对齐（低码率档降帧率/分辨率/加深缓冲）', () {
      final low = StreamTier.low;
      expect(low.bitrateKbps, lessThan(StreamTier.high.bitrateKbps));
      expect(low.maxFps, lessThan(StreamTier.high.maxFps));
      expect(low.maxWidth, lessThan(StreamTier.high.maxWidth));
      expect(low.bufferDepthMs, greaterThan(StreamTier.high.bufferDepthMs));
    });
  });

  group('档位索引映射', () {
    test('byIndex 映射 2/1，越界回落低码率档', () {
      expect(StreamTier.byIndex(2), StreamTier.high);
      expect(StreamTier.byIndex(1), StreamTier.medium);
      expect(StreamTier.byIndex(0), StreamTier.low);
      expect(StreamTier.byIndex(99), StreamTier.low);
    });
  });
}
