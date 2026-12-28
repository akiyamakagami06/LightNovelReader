# 自用轻小说阅读器 · 总设计案（DESIGN.md）

> 项目根目录：`E:\LightNovelReader`（纯英文无空格路径，避免 Flutter / Android Gradle 在 Windows 中文路径下编译报错）
> 目标平台：Android（本地可打包 APK） + iOS（通过 GitHub Actions 云端 macOS 自动打包未签名 IPA，手机端自签安装）
> 技术框架：Flutter（Dart）

---

## 1. 核心目标与第一版边界

### 第一版必做（First Playable）
1. **书架与本地导入**：干净的书架（列表/网格切换、继续阅读入口），支持导入本地 `TXT` 与 `EPUB`。
2. **统一书源引擎**：
   - 支持导入/管理自定义 JSON 书源规则（搜索、详情、分卷目录、正文与插图解析）。
   - 提供可配置的轻小说文库公开网页书源模板（遵守网站访问规则，不碰私有加密协议）。
3. **阅读器与 iOS 储存空间治理**：
   - 横排翻页/滚动阅读、字号/行距/页边距/日夜间配色、**默认聚焦当前分卷的目录面板**、章节插图灯箱（双指缩放）。
   - **严格区分存储目录**：
     - 永久数据（SQLite 数据库、设置、书源、本地导入书清单）→ `Application Support`（体积通常 < 10MB）。
     - 可重建缓存（在线章节正文、在线插图、封面图）→ 系统 **`Caches` 缓存目录**（iOS 空间紧张时可回收，不撑爆 iCloud 备份）。
   - **缓存上限与自动淘汰（LRU）**：默认上限 `200MB`（设置中可调 100MB / 200MB / 500MB），写入新缓存时若超限，自动删除**最久未打开**的章节和插图，并支持一键清空缓存。
4. **安卓 + iOS 无感自动云同步（WebDAV）**：
   - 只同步极小的纯文本 JSON 快照（通常仅几 KB～几十 KB），**不打包上传几百 MB 的原书和插图**。
   - 同步内容：书架列表、阅读进度（书ID + 卷/章 + 字符偏移量 + 更新时间戳）、书签、自定义书源列表。
   - 触发时机：切章、退出阅读器、回到前台时静默同步；冲突按“较新时间戳优先”自动合并。
   - 预留 `SyncProvider` 接口，第一版实现 `WebDavSyncProvider`，后续可零改动扩展 Cloudflare Workers / S3。

### 第一版明确不做（Parking Lot）
- 桌面小组件（WidgetKit / AppWidget）
- 仿真曲面纸页翻页
- 听书语音增强与自定义 SSML
- 局域网 Wi-Fi 传书续读
- 破解任何网站的私有加密接口或 DRM

---

## 2. 目录与分层架构（借鉴 MewX 2.0 清晰分层）

```text
E:\LightNovelReader\
├── DESIGN.md              # 本文件：总设计案
├── BLUEPRINT.md           # 第一版分阶段施工清单与验收标准
├── NEXT.md                # 唯一进度交接本（跨对话续接）
├── sdk\                   # 本项目专用的 Flutter SDK（不入 Git）
└── app\                   # Flutter 工程源码
    ├── lib\
    │   ├── main.dart
    │   ├── core\          # 主题、路径/缓存治理、日志、通用工具
    │   ├── data\
    │   │   ├── db\        # SQLite (sqflite) 表定义与 DAO
    │   │   ├── cache\     # Caches 目录读写 + LRU 容量限额管理器
    │   │   ├── source\    # 统一书源规则模型、解析器、内置模板
    │   │   ├── local\     # TXT / EPUB 本地解析与导入
    │   │   └── sync\      # SyncProvider 抽象 + WebDAV 增量合并实现
    │   └── ui\
    │       ├── bookshelf\ # 书架页（网格/列表 + 继续阅读）
    │       ├── discover\  # 搜索与在线发现页（按书源切换）
    │       ├── detail\    # 书籍详情与分卷目录页
    │       ├── reader\    # 阅读器、排版面板、本卷目录、插图灯箱
    │       └── settings\  # 书源管理、WebDAV 同步、缓存空间管理
    └── .github\workflows\ # 云端构建安卓 APK 与 iOS 未签名 IPA
```

---

## 3. 本地 SQLite 数据库设计（轻量、本地优先）

| 表名 | 用途 | 关键字段 |
| --- | --- | --- |
| `books` | 书架与书籍元数据 | `id`（稳定主键：`sourceId:bookKey` 或 `local:hash`）、`source_id`、`title`、`author`、`cover_url`、`intro`、`in_shelf`、`updated_at` |
| `chapters` | 分卷与章节目录 | `id`、`book_id`、`volume_name`、`chapter_index`、`title`、`url`、`cached_path`、`cached_bytes`、`last_read_at` |
| `reading_progress` | 阅读进度（同步核心） | `book_id`、`chapter_index`、`char_offset`、`chapter_title`、`updated_at` |
| `bookmarks` | 书签（同步核心） | `id`、`book_id`、`chapter_index`、`char_offset`、`excerpt`、`note`、`updated_at`、`deleted` |
| `book_sources` | 自定义书源配置 | `id`、`name`、`base_url`、`rule_json`、`enabled`、`updated_at` |

---

## 4. WebDAV 轻量同步文件格式（`sync-state.v1.json`）

在用户配置的 WebDAV 目录下仅读写一个极小文件（例如 `/LightNovelReader/sync-state.v1.json`）：

```json
{
  "schemaVersion": 1,
  "deviceId": "ios-xxxx",
  "updatedAt": 1735360000000,
  "shelf": [
    { "bookId": "wenku8:1234", "title": "...", "sourceId": "wenku8", "inShelf": true, "updatedAt": 1735360000000 }
  ],
  "progress": {
    "wenku8:1234": { "chapterIndex": 12, "charOffset": 450, "chapterTitle": "第二卷 第三章", "updatedAt": 1735360000000 }
  },
  "bookmarks": [],
  "sources": []
}
```

合并规则（幂等、不丢进度）：
1. 同步前先拉取远端 `sync-state.v1.json`（若不存在则直接创建）。
2. 每本书的 `progress`、`shelf`、`bookmarks`、`sources` 分别按 `updatedAt`（较新优先）逐条合并。
3. 将合并结果写回本地 SQLite，并上传覆盖远端文件（支持失败重试，不阻塞看书）。
