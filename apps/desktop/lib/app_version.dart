/// 应用版本号，必须与 pubspec.yaml 的 `version:` 保持一致。
///
/// 自动更新拿它和 GitHub 上最新 tag 比大小，写错了就会出现「明明装了新版还
/// 提示更新」或者「永远不提示」。`test/app_version_test.dart` 会拿 pubspec
/// 做一致性断言，改版本时两边一起改，否则 CI 直接红。
const String kAppVersion = '0.4.8';
