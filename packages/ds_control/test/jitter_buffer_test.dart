import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

void main() {
  group('JitterBuffer 抖动缓冲与乱序重排', () {
    test('顺序到达：poll 依次按序交付', () {
      final buf = JitterBuffer<int>(maxFrames: 8);
      buf.offer(0, 0, 0);
      buf.offer(1, 1, 0);
      buf.offer(2, 2, 0);

      expect(buf.poll(100), [0, 1, 2]);
      expect(buf.bufferedCount, 0);
    });

    test('乱序到达：缓冲后按序号顺序交付', () {
      final buf = JitterBuffer<int>(maxFrames: 8);
      buf.offer(2, 2, 0);
      buf.offer(1, 1, 0);
      buf.offer(0, 0, 0);

      expect(buf.poll(100), [0, 1, 2]);
      expect(buf.reordered, 2);
    });

    test('重复序号丢弃，不计入交付', () {
      final buf = JitterBuffer<int>(maxFrames: 8);
      buf.offer(0, 0, 0);
      buf.offer(0, 9, 0);

      expect(buf.poll(100), [0]);
      expect(buf.dropped, 1);
    });

    test('已过期序号丢弃', () {
      final buf = JitterBuffer<int>(maxFrames: 8);
      buf.offer(0, 0, 0);
      buf.poll(100);
      buf.offer(-1, 9, 0);

      expect(buf.dropped, 1);
      expect(buf.poll(100), isEmpty);
    });

    test('容量溢出丢弃序号最旧条目', () {
      final buf = JitterBuffer<int>(maxFrames: 3);
      for (var i = 0; i < 5; i++) {
        buf.offer(i, i, 0);
      }
      // 0、1 被溢出丢弃，缓存保留最新的 2、3、4。
      expect(buf.bufferedCount, 3);
      expect(buf.flush(), [2, 3, 4]);
      expect(buf.dropped, 2);
    });

    test('缺口在等待窗口内保留，不交付后续帧', () {
      final buf = JitterBuffer<int>(maxFrames: 8, maxWaitMs: 120);
      buf.offer(0, 0, 0);
      buf.offer(2, 2, 0);

      // 缺 1，等待窗口内 poll 只交付已就绪的 0，2 继续等待。
      expect(buf.poll(50), [0]);
      expect(buf.bufferedCount, 1);
    });

    test('缺口超时：放弃缺失帧，跳到当前队首交付', () {
      final buf = JitterBuffer<int>(maxFrames: 8, maxWaitMs: 120);
      buf.offer(0, 0, 0);
      buf.offer(2, 2, 0);

      buf.poll(50);
      // 超过等待窗口后，缺 1 的缺口被放弃，2 直接交付。
      expect(buf.poll(200), [2]);
      expect(buf.dropped, 1); // 缺失的序号 1
    });

    test('flush 释放全部剩余缓存', () {
      final buf = JitterBuffer<int>(maxFrames: 8);
      buf.offer(0, 0, 0);
      buf.offer(3, 3, 0);

      expect(buf.flush(), [0, 3]);
      expect(buf.bufferedCount, 0);
    });

    test('reset 清空缓存并重置期望序号', () {
      final buf = JitterBuffer<int>(maxFrames: 8);
      buf.offer(0, 0, 0);
      buf.offer(1, 1, 0);
      buf.reset(nextSeq: 10);
      expect(buf.bufferedCount, 0);
      expect(buf.nextSeq, 10);
    });

    test('缺口超时按缺失序号数累加丢弃计数', () {
      final buf = JitterBuffer<int>(maxFrames: 8, maxWaitMs: 120);
      buf.offer(0, 0, 0);
      buf.offer(3, 3, 0); // 缺 1、2
      buf.poll(50);
      expect(buf.poll(200), [3]);
      expect(buf.dropped, 2); // 缺失的 1、2
    });

    test('reset 不重置已丢弃 / 乱序计数', () {
      final buf = JitterBuffer<int>(maxFrames: 8);
      buf.offer(2, 2, 0);
      buf.offer(1, 1, 0);
      buf.offer(0, 0, 0);
      buf.poll(100);
      expect(buf.reordered, 2);
      buf.reset();
      expect(buf.dropped, 0);
      expect(buf.reordered, 2); // 乱序计数保留
    });
  });
}
