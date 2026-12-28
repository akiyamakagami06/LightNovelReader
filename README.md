# LightNovelReader · 自用跨端轻小说阅读器

面向 **Android** 与 **iOS** 的个人自用轻小说阅读器（Flutter 跨端实现），主打轻量可控、自定义书源、iOS 储存空间治理与 WebDAV 双端自动云同步。

## 核心功能

- **书架与本地导入**：网格/列表书架视图，支持导入本地 `TXT`（自动识别分卷分章）与 `EPUB`（解析目录、正文、封面与彩插）。
- **统一自定义书源引擎**：支持导入/编辑任意 JSON 书源规则（UTF-8 / GBK 自动转码、CSS 选择器与去广告节点），内置可编辑的轻小说文库公开网页书源模板。
- **轻小说阅读器**：奶白纸张 / 护眼浅绿 / 暗夜深墨三套主题、实时调字号/行距/边距、默认聚焦当前分卷的目录面板、彩插双指缩放灯箱、书签与阅读进度自动保存。
- **iOS / 本地储存空间治理**：所有在线章节与插图缓存严格落盘至系统 `Caches` 目录（不堆在 iOS 永久目录，不占用 iCloud 备份），支持 100 / 200 / 500 MB 容量上限与 LRU 自动淘汰最久未读缓存，支持一键清空。
- **WebDAV 轻量自动云同步**：仅读写几 KB 的 `sync-state.v1.json`（书架、进度、书签、自定义书源），按每条记录的较新时间戳自动合并，支持切章与回到前台时静默同步。

## 参考项目与灵感致谢

本项目全部源码均基于 Flutter **从零独立编写**（未复制任何第三方项目的私有模块或闭源组件）。在产品设计、架构分层与轻小说阅读体验上，参考了以下优秀开源项目的公开文档与设计思路，特此致谢并备注来源：

- **[mikufoxxx/Wenku8_Flutter](https://github.com/mikufoxxx/Wenku8_Flutter)**：参考了奶白纸张视觉基调、轻小说跨端阅读体验及移动端资源管理痛点分析。
- **[MewX/light-novel-library_Wenku8_Android](https://github.com/MewX/light-novel-library_Wenku8_Android)**：参考了其 2.0 版本的清晰分层架构（UI / Domain / Local SQLite / Remote）、按当前分卷聚焦的目录交互及插图灯箱设计思路。

### 主要开源依赖（pub.dev）

- `flutter` / `material_ui`、`sqflite`、`path_provider`、`path`、`http`、`html`、`xml`、`archive`、`charset`、`file_picker`、`crypto`

## 使用与内容声明

- 本项目仅提供阅读器界面、本地文件解析与通用自定义书源解析能力，**不内置任何小说内容，不破解任何网站的私有加密协议或 DRM**。
- 在线内容归各自来源站点与版权方所有，请仅用于个人学习与自用并遵守对应网站的使用规则。

## 云端自动打包（Android APK + iOS 未签名 IPA）

本仓库已配置 GitHub Actions 工作流（`.github/workflows/build.yml`）：
- 推送代码到 `main` / `master` 分支，或在 GitHub 仓库的 **Actions → Build Android & iOS** 页面点击 **Run workflow**，即可免费自动构建并下载：
  - `LightNovelReader-android-apk`（安卓安装包 `.apk`）
  - `LightNovelReader-ios-unsigned-ipa`（iOS 未签名安装包 `.ipa`，需自行使用自签工具或证书签名安装）
