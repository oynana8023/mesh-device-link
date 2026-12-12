import 'package:flutter/foundation.dart';

/// 归一化后的未捕获错误记录回调。
///
/// [message] 为可读错误摘要，[stackTrace] 可为空，[source] 区分框架错误
/// （`flutter`）与平台分派错误（`platform`）。
typedef UncaughtErrorHandler = void Function(
  String message,
  String? stackTrace,
  String source,
);

/// 安装全局错误处理器，把 Flutter 框架与平台分派的未捕获异常归一化后交给 [onError]。
///
/// 返回卸载函数：恢复安装前的原处理器，供仓库 `dispose` 时调用。
///
/// - [FlutterError.onError]：widget 构建 / 框架回调中的异常。
/// - [PlatformDispatcher.onError]：异步 / 原生通道抛回的未捕获异常；返回 true
///   表示错误已被本端处理，不再向外冒泡。
void Function() installGlobalErrorHandlers(UncaughtErrorHandler onError) {
  final previousFlutterOnError = FlutterError.onError;
  final previousPlatformOnError = PlatformDispatcher.instance.onError;

  FlutterError.onError = (details) {
    onError(
      details.exceptionAsString(),
      details.stack?.toString(),
      'flutter',
    );
    previousFlutterOnError?.call(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    onError(error.toString(), stack.toString(), 'platform');
    return true;
  };

  return () {
    FlutterError.onError = previousFlutterOnError;
    PlatformDispatcher.instance.onError = previousPlatformOnError;
  };
}
