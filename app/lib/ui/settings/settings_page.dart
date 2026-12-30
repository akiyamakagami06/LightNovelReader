import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../../data/cache/cache_manager.dart';
import '../../data/db/app_database.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../reader/chinese_converter.dart';
import '../reader/font_manager.dart';
import '../reader/reader_preferences.dart';
import 'font_settings_page.dart';
import 'haptics_service.dart';

/// Clean categorized Settings hub (inspired by Wenku8_Flutter's Preferences layout).
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.cacheManager,
    required this.syncManager,
    this.db,
    this.onDataSynced,
  });

  final CacheManager cacheManager;
  final SyncManager syncManager;
  final AppDatabase? db;
  final VoidCallback? onDataSynced;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Column(
          children: [
            const Text(
              '设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              'SYSTEM / PREFERENCES',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 1.4,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
        children: [
          if (db != null) ...[
            _CategoryCard(
              icon: Icons.grid_view_rounded,
              title: '使用方式',
              subtitle: '云端收藏联动、下拉同步与点屏翻页习惯',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => _UsageSettingsPage(db: db!),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _CategoryCard(
              icon: Icons.text_fields_rounded,
              title: '阅读与外观',
              subtitle: '字体选择与导入、翻页方式、排版间距与主题配色',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => _ReadingAppearanceSettingsPage(db: db!),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _CategoryCard(
              icon: Icons.speed_rounded,
              title: '性能与动效',
              subtitle: '振动反馈强度、按交互开关、试振与减少动态效果',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => _PerformanceEffectsSettingsPage(db: db!),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          _CategoryCard(
            icon: Icons.folder_copy_outlined,
            title: '数据与存储',
            subtitle: '缓存上限清理（防止占用过大）与 WebDAV 双端云同步',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => _StorageSyncSettingsPage(
                  cacheManager: cacheManager,
                  syncManager: syncManager,
                  onDataSynced: onDataSynced,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PerformanceEffectsSettingsPage extends StatefulWidget {
  const _PerformanceEffectsSettingsPage({required this.db});

  final AppDatabase db;

  @override
  State<_PerformanceEffectsSettingsPage> createState() =>
      _PerformanceEffectsSettingsPageState();
}

class _PerformanceEffectsSettingsPageState
    extends State<_PerformanceEffectsSettingsPage> {
  HapticMotionSettings _cfg = const HapticMotionSettings();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await AppHaptics.load(widget.db);
    if (!mounted) return;
    setState(() {
      _cfg = AppHaptics.current;
      _loading = false;
    });
  }

  Future<void> _save(HapticMotionSettings next) async {
    setState(() => _cfg = next);
    await AppHaptics.update(widget.db, next);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Column(
          children: [
            const Text(
              '性能与动效',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              'SYSTEM / EFFECTS',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 1.4,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                Text(
                  '交互动效',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: SwitchListTile(
                    secondary: const Icon(Icons.motion_photos_off_outlined),
                    title: const Text('减少动态效果'),
                    subtitle: const Text('关闭翻页与过渡动画，更省电且适合护眼阅读'),
                    value: _cfg.reduceMotion,
                    onChanged: (v) => _save(_cfg.copyWith(reduceMotion: v)),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '触感反馈',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.vibration_rounded),
                    title: const Text(
                      '振动反馈',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      _cfg.enabled
                          ? '已开启 · 当前强度：${_cfg.strength.label}'
                          : '已关闭（保留各项细分设置）',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (context) => _HapticSettingsPage(db: widget.db),
                        ),
                      );
                      await _load();
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _HapticSettingsPage extends StatefulWidget {
  const _HapticSettingsPage({required this.db});

  final AppDatabase db;

  @override
  State<_HapticSettingsPage> createState() => _HapticSettingsPageState();
}

class _HapticSettingsPageState extends State<_HapticSettingsPage> {
  HapticMotionSettings _cfg = const HapticMotionSettings();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await AppHaptics.load(widget.db);
    if (!mounted) return;
    setState(() {
      _cfg = AppHaptics.current;
      _loading = false;
    });
  }

  Future<void> _save(HapticMotionSettings next) async {
    setState(() => _cfg = next);
    await AppHaptics.update(widget.db, next);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Column(
          children: [
            const Text(
              '振动反馈',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              'SYSTEM / HAPTICS',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 1.4,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            '振动反馈',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: const Text('关闭后保留各项设置'),
                          value: _cfg.enabled,
                          onChanged: (v) => _save(_cfg.copyWith(enabled: v)),
                        ),
                        const Divider(height: 16),
                        const Text('全部强度'),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 8,
                                children: [
                                  for (final s in HapticStrength.values)
                                    ChoiceChip(
                                      label: Text(s.label),
                                      selected: _cfg.strength == s,
                                      onSelected: _cfg.enabled
                                          ? (_) async {
                                              await _save(
                                                _cfg.copyWith(strength: s),
                                              );
                                              await AppHaptics.triggerStrength(s);
                                            }
                                          : null,
                                    ),
                                ],
                              ),
                            ),
                            OutlinedButton(
                              onPressed: _cfg.enabled
                                  ? () => AppHaptics.triggerStrength(_cfg.strength)
                                  : null,
                              child: const Text('试振'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '按交互调整',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('按钮与选择'),
                        subtitle: const Text('点按按钮与切换选项'),
                        value: _cfg.onButtons,
                        onChanged: _cfg.enabled
                            ? (v) {
                                _save(_cfg.copyWith(onButtons: v));
                                if (v) AppHaptics.triggerStrength(_cfg.strength);
                              }
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('书架滑动'),
                        subtitle: const Text('滑动立体书脊经过每一本书时轻触反馈'),
                        value: _cfg.onShelfScroll,
                        onChanged: _cfg.enabled
                            ? (v) {
                                _save(_cfg.copyWith(onShelfScroll: v));
                                if (v) AppHaptics.shelfScroll();
                              }
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('阅读翻页'),
                        subtitle: const Text('翻页与切换章节时轻震提示'),
                        value: _cfg.onPageTurn,
                        onChanged: _cfg.enabled
                            ? (v) {
                                _save(_cfg.copyWith(onPageTurn: v));
                                if (v) AppHaptics.triggerStrength(_cfg.strength);
                              }
                            : null,
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('拖动刻度'),
                        subtitle: const Text('调整字号、行距、段距与页边距滑杆'),
                        value: _cfg.onSlider,
                        onChanged: _cfg.enabled
                            ? (v) {
                                _save(_cfg.copyWith(onSlider: v));
                                if (v) AppHaptics.sliderTick();
                              }
                            : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        leading: Icon(icon, size: 26),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(subtitle),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class _UsageSettingsPage extends StatefulWidget {
  const _UsageSettingsPage({required this.db});

  final AppDatabase db;

  @override
  State<_UsageSettingsPage> createState() => _UsageSettingsPageState();
}

class _UsageSettingsPageState extends State<_UsageSettingsPage> {
  bool _autoAddOnCloudFav = true;
  bool _autoSyncCloudOnRefresh = true;
  bool _tapToTurnPage = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final autoAddRaw = await widget.db.getSetting('shelf.autoAddOnCloudFav');
    final autoRefreshRaw = await widget.db.getSetting(
      'shelf.autoSyncCloudOnRefresh',
    );
    final reader = await ReaderSettings.load(widget.db);
    if (!mounted) return;
    setState(() {
      _autoAddOnCloudFav = autoAddRaw == null || autoAddRaw == 'true';
      _autoSyncCloudOnRefresh =
          autoRefreshRaw == null || autoRefreshRaw == 'true';
      _tapToTurnPage = reader.tapToTurnPage;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('使用方式')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('云端收藏时自动加入本地书架'),
                        subtitle: const Text('在详情页点「云端收藏」时同步收入本机书架'),
                        value: _autoAddOnCloudFav,
                        onChanged: (v) async {
                          setState(() => _autoAddOnCloudFav = v);
                          await widget.db.setSetting(
                            'shelf.autoAddOnCloudFav',
                            v ? 'true' : 'false',
                          );
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('下拉书架时自动同步文库云书架'),
                        subtitle: const Text('下拉刷新书架时顺手拉取官网新增收藏'),
                        value: _autoSyncCloudOnRefresh,
                        onChanged: (v) async {
                          setState(() => _autoSyncCloudOnRefresh = v);
                          await widget.db.setSetting(
                            'shelf.autoSyncCloudOnRefresh',
                            v ? 'true' : 'false',
                          );
                        },
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        title: const Text('翻页模式下允许点击屏幕左右翻页'),
                        subtitle: const Text('点右侧下一页、点左侧上一页、点中间呼出菜单'),
                        value: _tapToTurnPage,
                        onChanged: (v) async {
                          setState(() => _tapToTurnPage = v);
                          await widget.db.setSetting(
                            'reader.tapToTurnPage',
                            v ? 'true' : 'false',
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _ReadingAppearanceSettingsPage extends StatefulWidget {
  const _ReadingAppearanceSettingsPage({required this.db});

  final AppDatabase db;

  @override
  State<_ReadingAppearanceSettingsPage> createState() =>
      _ReadingAppearanceSettingsPageState();
}

class _ReadingAppearanceSettingsPageState
    extends State<_ReadingAppearanceSettingsPage> {
  ReaderSettings _settings = const ReaderSettings();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await FontManager.ensureAllLocalFontsLoaded();
    final s = await ReaderSettings.load(widget.db);
    if (!mounted) return;
    setState(() {
      _settings = s;
      _loading = false;
    });
  }

  Future<void> _update(ReaderSettings next) async {
    setState(() => _settings = next);
    await next.save(widget.db);
  }

  @override
  Widget build(BuildContext context) {
    final palette = _settings.theme;
    return Scaffold(
      appBar: AppBar(title: const Text('阅读与外观')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                // Live reading preview
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: _settings.horizontalPadding,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: palette.background,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_settings.firstLineIndent ? '　　' : ''}风穿过旧校舍的走廊，带来淡淡的纸张清香。',
                        style: TextStyle(
                          fontFamily: _settings.resolvedFontFamily,
                          fontSize: _settings.fontSize,
                          height: _settings.lineHeight,
                          color: palette.text,
                        ),
                      ),
                      SizedBox(height: _settings.paragraphSpacing),
                      Text(
                        '${_settings.firstLineIndent ? '　　' : ''}「这里就是故事开始的地方呢。」她轻声说道。',
                        style: TextStyle(
                          fontFamily: _settings.resolvedFontFamily,
                          fontSize: _settings.fontSize,
                          height: _settings.lineHeight,
                          color: palette.text,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.font_download_outlined),
                    title: const Text(
                      '字体设置（内置思源宋体 / 霞鹜文楷）',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '当前：${FontManager.labelForFontId(_settings.fontFamilyId)} · 支持下载和导入 .ttf/.otf',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (context) => FontSettingsPage(db: widget.db),
                        ),
                      );
                      await _load();
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '翻页方式',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final mode in ReaderPageTurnMode.values)
                              ChoiceChip(
                                label: Text(mode.label),
                                selected: _settings.pageTurnMode == mode,
                                onSelected: (_) => _update(
                                  _settings.copyWith(pageTurnMode: mode),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _settings.pageTurnMode.desc,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '简繁转换',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final mode in ChineseConvertMode.values)
                              ChoiceChip(
                                label: Text(mode.label),
                                selected: _settings.chineseConvert == mode,
                                onSelected: (_) => _update(
                                  _settings.copyWith(chineseConvert: mode),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '纸张主题配色',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final preset in ReaderThemePreset.values)
                              ChoiceChip(
                                label: Text(preset.label),
                                selected: _settings.theme == preset,
                                onSelected: (_) =>
                                    _update(_settings.copyWith(theme: preset)),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '字号与排版间距',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        _sliderRow(
                          label: '字号',
                          value: _settings.fontSize,
                          min: 14,
                          max: 28,
                          divisions: 14,
                          valueText: _settings.fontSize.toStringAsFixed(0),
                          onChanged: (v) =>
                              _update(_settings.copyWith(fontSize: v)),
                        ),
                        _sliderRow(
                          label: '行距',
                          value: _settings.lineHeight,
                          min: 1.4,
                          max: 2.2,
                          divisions: 8,
                          valueText: _settings.lineHeight.toStringAsFixed(1),
                          onChanged: (v) =>
                              _update(_settings.copyWith(lineHeight: v)),
                        ),
                        _sliderRow(
                          label: '段距',
                          value: _settings.paragraphSpacing,
                          min: 4,
                          max: 28,
                          divisions: 12,
                          valueText: _settings.paragraphSpacing.toStringAsFixed(0),
                          onChanged: (v) =>
                              _update(_settings.copyWith(paragraphSpacing: v)),
                        ),
                        _sliderRow(
                          label: '边距',
                          value: _settings.horizontalPadding,
                          min: 12,
                          max: 36,
                          divisions: 6,
                          valueText: _settings.horizontalPadding.toStringAsFixed(0),
                          onChanged: (v) =>
                              _update(_settings.copyWith(horizontalPadding: v)),
                        ),
                        const Divider(height: 1),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('段落首行缩进两格'),
                          value: _settings.firstLineIndent,
                          onChanged: (v) =>
                              _update(_settings.copyWith(firstLineIndent: v)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String valueText,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(width: 48, child: Text(label)),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            divisions: divisions,
            value: value,
            label: valueText,
            onChanged: onChanged,
          ),
        ),
        SizedBox(width: 34, child: Text(valueText)),
      ],
    );
  }
}

class _StorageSyncSettingsPage extends StatefulWidget {
  const _StorageSyncSettingsPage({
    required this.cacheManager,
    required this.syncManager,
    this.onDataSynced,
  });

  final CacheManager cacheManager;
  final SyncManager syncManager;
  final VoidCallback? onDataSynced;

  @override
  State<_StorageSyncSettingsPage> createState() =>
      _StorageSyncSettingsPageState();
}

class _StorageSyncSettingsPageState extends State<_StorageSyncSettingsPage> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passController = TextEditingController();

  int _usedBytes = 0;
  int _maxBytes = CacheManager.defaultMaxBytes;
  int _fileCount = 0;
  bool _loading = true;

  bool _syncEnabled = false;
  int _lastSyncAt = 0;
  bool _syncBusy = false;
  String? _syncStatus;

  @override
  void initState() {
    super.initState();
    _refreshAll();
  }

  @override
  void dispose() {
    _urlController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  Future<void> _refreshAll() async {
    final used = await widget.cacheManager.totalCachedBytes();
    final max = await widget.cacheManager.getMaxBytes();
    final count = await widget.cacheManager.cachedFileCount();
    final syncCfg = await widget.syncManager.loadConfig();
    if (!mounted) return;
    setState(() {
      _usedBytes = used;
      _maxBytes = max;
      _fileCount = count;
      _syncEnabled = syncCfg.enabled;
      _lastSyncAt = syncCfg.lastSyncAt;
      _urlController.text = syncCfg.baseUrl;
      _userController.text = syncCfg.username;
      _passController.text = syncCfg.password;
      _loading = false;
    });
  }

  WebDavConfig _currentFormConfig() => WebDavConfig(
    enabled: _syncEnabled,
    baseUrl: _urlController.text.trim(),
    username: _userController.text.trim(),
    password: _passController.text,
    lastSyncAt: _lastSyncAt,
  );

  Future<void> _saveAndTestWebDav() async {
    setState(() {
      _syncBusy = true;
      _syncStatus = '正在测试 WebDAV 连接…';
    });
    final cfg = _currentFormConfig();
    try {
      await widget.syncManager.saveConfig(cfg);
      await widget.syncManager.testConfig(cfg);
      if (!mounted) return;
      setState(() => _syncStatus = '连接成功！配置已保存');
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncStatus = '连接失败：$e');
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  Future<void> _syncNow() async {
    setState(() {
      _syncBusy = true;
      _syncStatus = '正在同步书架、进度、书签与书源…';
    });
    final cfg = _currentFormConfig();
    try {
      await widget.syncManager.saveConfig(cfg);
      final result = await widget.syncManager.syncNow(overrideConfig: cfg);
      widget.onDataSynced?.call();
      if (!mounted) return;
      setState(() {
        _lastSyncAt = result.syncedAt;
        _syncStatus =
            '同步完成：${result.bookCount} 本书、${result.progressCount} 条进度、${result.sourceCount} 个书源';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _syncStatus = '同步失败：$e');
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  Future<void> _setLimitMb(int mb) async {
    await widget.cacheManager.setMaxBytes(mb * 1024 * 1024);
    await _refreshAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('在线缓存上限已设为 $mb MB，超限旧缓存会自动清理')),
    );
  }

  Future<void> _clearCache() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空在线缓存'),
        content: const Text('只清理可重新下载的在线章节和插图缓存，不会删除书架、进度、书签、字体和本地导入书籍。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.cacheManager.clearAll();
      await _refreshAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('在线缓存已清空')),
      );
    }
  }

  String _formatTime(int ms) {
    if (ms <= 0) return '尚未同步';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ratio = _maxBytes > 0 ? (_usedBytes / _maxBytes).clamp(0.0, 1.0) : 0.0;
    final currentMb = (_maxBytes / (1024 * 1024)).round();

    return Scaffold(
      appBar: AppBar(title: const Text('数据与存储')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.cleaning_services_rounded),
                            const SizedBox(width: 8),
                            Text(
                              '储存空间与缓存治理',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          defaultTargetPlatform == TargetPlatform.iOS
                              ? '所有在线章节和插图均存放在系统 Caches 目录，不占用 iCloud 备份；超过上限会自动清理最久未读的缓存。'
                              : '所有在线章节和插图均存放在应用缓存目录，超过上限会自动清理最久未读的缓存，不占用多余储存空间。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '当前已用：${CacheManager.formatBytes(_usedBytes)}（$_fileCount 个文件）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text('上限：$currentMb MB'),
                          ],
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(value: ratio),
                        const SizedBox(height: 16),
                        const Text('缓存容量上限'),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final mb in CacheManager.presetLimitsMb)
                              ChoiceChip(
                                label: Text('$mb MB'),
                                selected: currentMb == mb,
                                onSelected: (_) => _setLimitMb(mb),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: _refreshAll,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('刷新统计'),
                            ),
                            const SizedBox(width: 12),
                            FilledButton.tonalIcon(
                              onPressed: _clearCache,
                              icon: const Icon(Icons.delete_sweep_rounded),
                              label: const Text('一键清空缓存'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.cloud_sync_rounded),
                                const SizedBox(width: 8),
                                Text(
                                  'WebDAV 自动云同步',
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                              ],
                            ),
                            Switch(
                              value: _syncEnabled,
                              onChanged: (v) async {
                                setState(() => _syncEnabled = v);
                                await widget.syncManager.saveConfig(
                                  _currentFormConfig(),
                                );
                              },
                            ),
                          ],
                        ),
                        Text(
                          '仅同步几 KB 的书架、阅读进度、书签与书源，按较新时间自动合并（推荐坚果云或自建 WebDAV）。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _urlController,
                          decoration: const InputDecoration(
                            labelText: 'WebDAV 目录地址',
                            hintText:
                                'https://dav.jianguoyun.com/dav/LightNovelReader',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _userController,
                          decoration: const InputDecoration(
                            labelText: '账号 / 邮箱',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _passController,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: '应用密码（非登录密码）',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '上次同步：${_formatTime(_lastSyncAt)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (_syncStatus != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _syncStatus!,
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            OutlinedButton(
                              onPressed: _syncBusy ? null : _saveAndTestWebDav,
                              child: const Text('保存并测试'),
                            ),
                            const SizedBox(width: 12),
                            FilledButton.icon(
                              onPressed: _syncBusy ? null : _syncNow,
                              icon: const Icon(Icons.sync_rounded),
                              label: const Text('立即同步'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
