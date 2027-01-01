import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:desktop/app_version.dart';

void main() {
  test('kAppVersion 与 pubspec 的 version 一致', () {
    final lines = File('pubspec.yaml').readAsLinesSync();
    final versionLine =
        lines.firstWhere((line) => line.trimLeft().startsWith('version:'));
    final pubspecVersion = versionLine.split(':')[1].trim().split('+').first;
    expect(kAppVersion, pubspecVersion);
  });

  test('kAppVersion 能被自动更新的版本解析器认出来', () {
    expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(kAppVersion), isTrue);
  });
}
