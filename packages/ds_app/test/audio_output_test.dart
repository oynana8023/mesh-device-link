import 'package:ds_app/audio_output.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseAudioOutputEndpoints', () {
    test('结构非法时返回空表', () {
      expect(parseAudioOutputEndpoints(null), isEmpty);
      expect(parseAudioOutputEndpoints('x'), isEmpty);
      expect(parseAudioOutputEndpoints(const {'outputs': 'x'}), isEmpty);
    });

    test('解析字符串端点 ID（Windows）与默认标记', () {
      final list = parseAudioOutputEndpoints(const {
        'outputs': [
          {
            'id': '{0.0.0.00000000}.{abc}',
            'name': '扬声器 (Realtek)',
            'default': true,
          },
        ],
      });
      expect(list, hasLength(1));
      expect(list.first.id, '{0.0.0.00000000}.{abc}');
      expect(list.first.label, '扬声器 (Realtek)');
      expect(list.first.isDefault, isTrue);
    });

    test('保留整数端点 ID（Android）不转成字符串', () {
      final list = parseAudioOutputEndpoints(const {
        'outputs': [
          {'id': 7, 'name': '蓝牙音箱'},
        ],
      });
      expect(list.single.id, 7);
      expect(list.single.id, isA<int>());
      expect(list.single.isDefault, isFalse);
    });

    test('名称缺失时用端点键兜底，不出空白行', () {
      final list = parseAudioOutputEndpoints(const {
        'outputs': [
          {'id': 'dev-x'},
          {'id': 'dev-y', 'name': '   '},
        ],
      });
      expect(list.map((e) => e.label), ['dev-x', 'dev-y']);
    });

    test('跳过缺 id 的项与非法项', () {
      final list = parseAudioOutputEndpoints(const {
        'outputs': [
          {'name': '没有 id'},
          'not-a-map',
          {'id': 'ok'},
        ],
      });
      expect(list.map((e) => e.key), ['ok']);
    });
  });
}
