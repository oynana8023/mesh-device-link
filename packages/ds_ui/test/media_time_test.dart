import 'package:flutter_test/flutter_test.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  group('formatMediaMs 播放时长格式化', () {
    test('null / 非正时长返回空串', () {
      expect(formatMediaMs(null), '');
      expect(formatMediaMs(0), '');
      expect(formatMediaMs(-1200), '');
    });

    test('不足一分钟按 m:ss 且秒补零', () {
      expect(formatMediaMs(59000), '0:59');
      expect(formatMediaMs(4230), '0:04');
    });

    test('超过一分钟正确换算分秒', () {
      expect(formatMediaMs(65000), '1:05');
      expect(formatMediaMs(3661000), '61:01');
    });
  });
}
