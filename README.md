# LightNovelReader · 跨端轻小说阅读器

面向 **Android** 与 **iOS** 的开源轻小说阅读器，**使用 Gemini 基于 Flutter (Dart) 从头独立编写**。主打轻量可控、高定原创书架视觉、自定义书源、iOS 储存空间治理与 WebDAV 双端自动云同步。

> **原创与编写声明**：本项目全部业务与界面源码均借助 **Gemini** 基于 **Flutter** 从零独立编写，**未复制或直接复用任何第三方阅读器项目的源代码**。

## 核心特性

- **原创高定书架与多元陈列**：
  - 思源宋体刊头、本周阅读时长与连续阅读天数徽章、底部悬浮 Hi-Fi 导航栏与一键「▶ 续读」；
  - 支持 **立体书架**（纤薄回环立体书脊）、**一卷胶片**（跟随主题色的 35mm 半透胶片）、**黑胶书票**（黑胶唱片封套 + 藏书票）自由切换，展台支持自定义显示本数（默认最近阅读 10 本）；
  - 下方「藏书单」支持 **手账单** 与 **画报格** 自由切换。
- **莫奈主题引擎与点击落樱**：
  - 内置 **温润纸书 / 极简日系 / 封面氛围** 三套视觉风格 × 浅色 / 暗夜 / 跟随系统 × **雾松、浅海、鸢尾、胭脂、麦穗、石墨** 6 套莫奈主色及自定义调色（阅读器保留独立护眼配色）；
  - 支持可在设置中随时开关的 **点击落樱动效**（阅读正文时自动静默，不打扰看书）。
- **本地导入与统一自定义书源引擎**：
  - 支持导入本地 `TXT`（自动识别编码与分卷分章）与 `EPUB`（解析目录、正文、封面与彩插）；
  - 支持导入/编辑自定义 JSON 书源规则（UTF-8 / GBK 自动转码、CSS 选择器解析），内置轻小说文库公开网页书源模板，发现页同步支持立体书架浏览。
- **沉浸阅读器与 iOS 储存空间治理**：
  - 横排翻页 / 滚动阅读、内置思源宋体与霞鹜文楷、简繁转换、默认聚焦当前分卷目录、彩插双指缩放灯箱、书签与阅读统计；
  - 在线章节与插图缓存严格落盘至系统 `Caches` 目录（不占用 iCloud 备份），支持 100 / 200 / 500 MB 上限与 LRU 自动淘汰、一键清空缓存。
- **WebDAV 轻量自动云同步**：
  - 仅同步几 KB 的 `sync-state.v1.json`（书架、进度、书签、自定义书源），按时间戳自动合并冲突，切章与回到前台静默同步。

## 灵感与参考项目致谢

本项目在产品交互、分层架构与轻小说阅读体验的设计上，借鉴了以下优秀开源项目的公开文档与设计理念，特此致谢并明确标明来源：

- **[mikufoxxx/Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)**：
  - **立体书架（立体书脊阵列）** 与 **莫奈主题配色系统** 的核心交互与配色理念均借鉴自该项目；
  - 同时参考了其轻小说跨端阅读体验及移动端资源管理痛点分析。
- **[MewX/light-novel-library_Wenku8_Android](https://github.com/MewX/light-novel-library_Wenku8_Android)**：
  - 借鉴了其 2.0 版本的清晰分层架构（UI / Domain / Local SQLite / Remote）、按当前分卷聚焦的目录交互及插图灯箱设计思路。

## 开源组件与随包资源说明

- **主要 Flutter / Dart 依赖（pub.dev）**：`flutter`、`material_ui`、`sqflite`、`path_provider`、`path`、`http`、`html`、`xml`、`archive`、`charset`、`file_picker`、`crypto`、`webview_flutter`。
- **随包开源字体**：
  - 思源宋体（Source Han Serif CN）— SIL Open Font License 1.1
  - 霞鹜文楷 Lite（LXGW WenKai Lite）— SIL Open Font License 1.1
- **随包简繁转换词表**：
  - `TSCharacters.txt` / `STCharacters.txt` 来自 [OpenCC](https://github.com/BYVoid/OpenCC) — Apache License 2.0

## 使用与内容声明

- 本项目仅提供阅读器界面、本地文件解析与通用自定义书源解析能力，**不内置任何小说内容，不破解任何网站的私有加密协议或 DRM**。
- 在线内容归各自来源站点与版权方所有，请仅用于个人学习与自用并遵守对应网站的使用规则。

## 云端自动打包（Android APK + iOS 未签名 IPA）

本仓库已配置 GitHub Actions 工作流（`.github/workflows/build.yml`）：
- 推送代码到 `main` 分支，或在 GitHub 仓库的 **Actions → Build Android & iOS** 页面点击 **Run workflow**，即可自动构建并下载：
  - `LightNovelReader-android-apk`（安卓安装包 `.apk`）
  - `LightNovelReader-ios-unsigned-ipa`（iOS 未签名安装包 `.ipa`，需自行使用自签工具或证书签名安装）

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
