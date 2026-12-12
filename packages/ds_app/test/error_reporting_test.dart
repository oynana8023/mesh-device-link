import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';

void main() {
  group('全局错误处理器', () {
    test('框架错误归一化后交给回调，卸载恢复原处理器', () {
      final previousFlutter = FlutterError.onError;
      final previousPlatform = PlatformDispatcher.instance.onError;
      String? message;
      String? source;
      final restore = installGlobalErrorHandlers((msg, stack, src) {
        message = msg;
        source = src;
      });

      FlutterError.onError!(
        FlutterErrorDetails(exception: 'boom', stack: StackTrace.empty),
      );

      expect(message, 'boom');
      expect(source, 'flutter');

      restore();
      expect(identical(FlutterError.onError, previousFlutter), isTrue);
      expect(identical(PlatformDispatcher.instance.onError, previousPlatform),
          isTrue);
    });

    test('平台分派错误交回调并标记已处理，卸载恢复', () {
      final previousPlatform = PlatformDispatcher.instance.onError;
      String? message;
      String? source;
      final restore = installGlobalErrorHandlers((msg, stack, src) {
        message = msg;
        source = src;
      });

      final handled =
          PlatformDispatcher.instance.onError!('native err', StackTrace.empty);

      expect(handled, isTrue);
      expect(message, 'native err');
      expect(source, 'platform');

      restore();
      expect(identical(PlatformDispatcher.instance.onError, previousPlatform),
          isTrue);
    });
  });
}
