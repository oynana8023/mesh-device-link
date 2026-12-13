import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:material_ui/material_ui.dart';

import 'app_strings.dart';

/// 应用支持的语言（F-03.4）。
///
/// 当前仅落地中文（zh）与英文（en）两个条目；英文为最小可切换集合，
/// 其余文案仍回落中文，待逐屏迁移时补齐，不在此以占位符冒充完整翻译。
enum AppLocale {
  zh,
  en,
}

extension AppLocaleX on AppLocale {
  /// 对应的 Flutter [Locale]。
  Locale get locale => Locale(name);

  /// 从系统/设置传入的 [Locale] 解析为受支持的条目；未识别一律回落中文。
  static AppLocale resolve(Locale? locale) {
    if (locale?.languageCode == 'en') return AppLocale.en;
    return AppLocale.zh;
  }

  /// 从持久化的语言串解析为受支持条目；空串 / null / 未知值返回 null，
  /// 表示跟随系统，不强行固定语言。
  static AppLocale? fromStorage(String? raw) {
    switch (raw) {
      case 'zh':
        return AppLocale.zh;
      case 'en':
        return AppLocale.en;
      default:
        return null;
    }
  }
}

/// 由持久化语言串解析出固定 [Locale]；跟随系统时返回 null，交由
/// `MaterialApp` 按系统语言与 supportedLocales 解析。
Locale? localeFromStorage(String? raw) => AppLocaleX.fromStorage(raw)?.locale;

/// 按当前语言提供视图文案的字典。
///
/// 中文不另存一份，直接委托现有静态 [AppStrings]；英文只覆盖确定可译的
/// 短词，未覆盖项回落中文，避免翻译不确定或占位填充。
class AppStringsDictionary {
  final AppLocale locale;

  const AppStringsDictionary(this.locale);

  bool get _isEn => locale == AppLocale.en;

  // ---- 底部导航 ----

  String get navOverview => _isEn ? 'Overview' : AppStrings.navOverview;
  String get navDevices => _isEn ? 'Devices' : AppStrings.navDevices;
  String get navFiles => _isEn ? 'Files' : AppStrings.navFiles;
  String get navAlerts => _isEn ? 'Alerts' : AppStrings.navAlerts;
  String get navSettings => _isEn ? 'Settings' : AppStrings.navSettings;

  // ---- 通用按钮 ----

  String get cancel => _isEn ? 'Cancel' : AppStrings.cancel;
  String get reject => _isEn ? 'Decline' : AppStrings.reject;
  String get accept => _isEn ? 'Accept' : AppStrings.accept;
  String get retry => _isEn ? 'Retry' : AppStrings.retry;

  // ---- 连接态 ----

  String get deviceConnected =>
      _isEn ? 'Connected' : AppStrings.deviceConnected;
  String get deviceDisconnected =>
      _isEn ? 'Not connected' : AppStrings.deviceDisconnected;

  // ---- 设置分组 ----

  String get sectionGeneral => _isEn ? 'General' : AppStrings.sectionGeneral;
  String get sectionMaintain =>
      _isEn ? 'Maintenance' : AppStrings.sectionMaintain;
  String get sectionLanguage => _isEn ? 'Language' : AppStrings.sectionLanguage;
  String get langSystem => _isEn ? 'System' : AppStrings.langSystem;
  String get langZh => AppStrings.langZh;
  String get langEn => AppStrings.langEn;
}

/// 绑定到当前 `Locale` 的多语言入口。
///
/// 视图通过 `AppLocalizations.of(context).strings.xxx` 取值；delegate 负责
/// 在语言变化时重新加载本对象。既有静态 [AppStrings] 调用点的逐屏迁移
/// 由后续任务跟进。
class AppLocalizations {
  final Locale locale;
  final AppStringsDictionary strings;

  AppLocalizations(this.locale)
      : strings = AppStringsDictionary(AppLocaleX.resolve(locale));

  /// 从组件树解析当前 [AppLocalizations]；缺失时返回 null，由调用方兜底。
  static AppLocalizations? maybeOf(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations);

  /// 从组件树解析当前 [AppLocalizations]；缺失时抛异常。
  static AppLocalizations of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('未在组件树中挂载 AppLocalizationsDelegate'));
}

/// 自实现的多语言 delegate，不依赖 `flutter_localizations` 包。
class AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      const ['zh', 'en'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(AppLocalizations(locale));

  @override
  bool shouldReload(AppLocalizationsDelegate old) => false;
}

/// 应用全量本地化 delegate 单一出口：Global 组件文案（material_ui 聚合的
/// Cupertino / Material / Widgets）+ 自实现业务字典。
const List<LocalizationsDelegate<dynamic>> appLocalizationDelegates = [
  ...GlobalMaterialLocalizations.delegates,
  AppLocalizationsDelegate(),
];
