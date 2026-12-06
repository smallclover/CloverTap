# 三叶窗共享关于页

从 `package:clovertap_about/clovertap_about.dart` 导入 `CloverAboutPage`。PC 与安卓各自提供实际版本号，并在宿主应用的 `pubspec.yaml` 中打包同一份模型清单。默认文件为 `assets/models/model-art.json`。

```dart
CloverAboutPage(
  version: version,
  buildNumber: buildNumber,
  onOpenExternal: openExternal,
  onOpenPlatformNotices: openPlatformNotices,
)
```

外链回调成功时返回 `true`。回调缺省、返回 `false` 或抛出异常时，关于页提供可选择和复制的地址。Windows 可传入 `onOpenPlatformNotices` 打开本机发行包的许可文件。应用内的 Flutter 许可列表和 Iroh 全文由随包资源提供。

## 两端的语言设置

`package:clovertap_about/clover_locale.dart` 提供 `cloverSupportedLocales`（`zh_CN`、`en`、`ja`）及 `resolveCloverLocale(String? preference, Iterable<Locale> systemLocales)`。宿主独立保存 `system`、`zh`、`en` 或 `ja`，更新设置后重建 `MaterialApp`。让 Flutter 将完整系统语言列表传给回调，在系统语言改变时会重新匹配。

```dart
MaterialApp(
  supportedLocales: cloverSupportedLocales,
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  localeListResolutionCallback: (locales, _) =>
      resolveCloverLocale(preference, locales ?? const <Locale>[]),
  home: home,
)
```

`GlobalMaterialLocalizations` 来自 Flutter SDK 的 `flutter_localizations` 包。关于页和图标设置读取当前 `Localizations` 的语言。宿主将已本地化的作用范围传给 `AppIconSetting.scope`。在模型系列名的显示位置可使用 `package:clovertap_about/model_families.dart` 的 `cloverModelFamilyName(String? family, Locale locale)`。未收录的系列返回 `null`，调用方可显示原始标识。

## 第三方许可与署名

Iroh 1.6.0 的 `Cargo.toml` 声明 `MIT OR Apache-2.0`。MIT 和 Apache-2.0 全文来自该 crate 记录的上游提交。包内的 `iroh-NOTICE.txt` 与发行 crate 的 `LICENSE-BSD3` 字节一致，保留其中的 Tailscale 署名和 BSD 3-Clause 条款。 [Iroh 上游提交](https://github.com/n0-computer/iroh/tree/9432590936f1bb9b7ad6d3933d5584c0da1478fd)

OpenCode 工具拟人署名 ZipZipPipe，来源为作者原帖末图。 [原帖](https://www.bilibili.com/opus/1233069202138464289) · [作者声明](https://www.bilibili.com/video/BV1bARXBYEZz/)
