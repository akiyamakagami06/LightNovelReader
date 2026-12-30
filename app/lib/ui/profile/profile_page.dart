import 'package:material_ui/material_ui.dart';

import '../../data/cache/cache_manager.dart';
import '../../data/db/app_database.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../account/account_center_page.dart';
import '../settings/settings_page.dart';
import '../settings/theme_appearance_page.dart';
import '../sources/sources_page.dart';
import '../theme/app_theme.dart';
import '../widgets/editorial_widgets.dart';
import 'bookmarks_page.dart';
import 'reading_stats_page.dart';

/// "我的" tab: clean personal archive hub housing Account Center, Book Sources,
/// categorized Settings, and About info.
class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.db,
    required this.cacheManager,
    required this.sourceEngine,
    required this.syncManager,
    this.onDataChanged,
  });

  final AppDatabase db;
  final CacheManager cacheManager;
  final BookSourceEngine sourceEngine;
  final SyncManager syncManager;
  final VoidCallback? onDataChanged;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _wenkuLoggedIn = false;

  @override
  void initState() {
    super.initState();
    _checkLoginStatus();
  }

  Future<void> _checkLoginStatus() async {
    final logged = await widget.sourceEngine.hasCookie('wenku8_web');
    if (!mounted) return;
    setState(() => _wenkuLoggedIn = logged);
  }

  void _showAboutDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('关于轻小说阅读器'),
        content: const Text(
          '版本：1.0.0\n\n'
          '一款支持轻小说文库、自定义书源与本地 TXT/EPUB 的跨平台个人阅读器。\n\n'
          '界面与功能灵感致谢：\n'
          '• mikufoxxx / Wenku8_Flutter\n'
          '• MewX / light-novel-library_Wenku8_Android\n\n'
          '内置开源字体：思源宋体、霞鹜文楷。',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);

    Widget list = ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 120),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            '账号与阅读',
            style: TextStyle(
              fontFamily: 'SourceHanSerif',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
        ),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 12,
            ),
            leading: const Icon(Icons.account_box_outlined, size: 30),
            title: Text(
              _wenkuLoggedIn ? '轻小说文库账号（已登录）' : '书源账号中心',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              _wenkuLoggedIn
                  ? '点此查看积分、每日签到、同步云书架或切换其他书源账号'
                  : '登录轻小说文库 / 轻之文库账号，开启签到与云书架同步',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => AccountCenterPage(
                    db: widget.db,
                    engine: widget.sourceEngine,
                    onShelfChanged: widget.onDataChanged,
                  ),
                ),
              );
              await _checkLoginStatus();
            },
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            leading: const Icon(Icons.bar_chart_rounded, size: 26),
            title: const Text(
              '统计',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('藏书统计、最近阅读记录与续读入口'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => ReadingStatsPage(
                  db: widget.db,
                  sourceEngine: widget.sourceEngine,
                  syncManager: widget.syncManager,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            leading: const Icon(Icons.bookmark_border_rounded, size: 26),
            title: const Text(
              '书签',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('集中查看所有收藏的阅读位置，点击直达'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => BookmarksPage(
                  db: widget.db,
                  sourceEngine: widget.sourceEngine,
                  syncManager: widget.syncManager,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            '外观与系统',
            style: TextStyle(
              fontFamily: 'SourceHanSerif',
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
        ),
        ValueListenableBuilder<AppThemeSettings>(
          valueListenable: AppThemeController.notifier,
          builder: (context, themeCfg, _) {
            return Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                leading: Icon(
                  Icons.palette_outlined,
                  size: 26,
                  color: cs.primary,
                ),
                title: const Text(
                  '主题配色与界面风格',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('当前：${themeCfg.summaryLabel}'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => ThemeAppearancePage(db: widget.db),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            leading: const Icon(Icons.extension_outlined, size: 26),
            title: const Text(
              '书源管理',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('管理轻小说文库、轻之文库及导入自定义 JSON 书源'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => SourcesPage(db: widget.db),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            leading: const Icon(Icons.settings_outlined, size: 26),
            title: const Text(
              '设置',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('使用方式、阅读与外观、性能动效与云同步'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => SettingsPage(
                  db: widget.db,
                  cacheManager: widget.cacheManager,
                  syncManager: widget.syncManager,
                  onDataSynced: widget.onDataChanged,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            leading: const Icon(Icons.info_outline_rounded, size: 26),
            title: const Text(
              '关于',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('版本 1.0.0 · 开源参考与内置字体说明'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showAboutDialog,
          ),
        ),
      ],
    );

    if (tokens.visualStyle != AppVisualStyle.minimal) {
      list = EditorialGridBackground(child: list);
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: cs.primary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              '我的',
              style: TextStyle(
                fontFamily: 'SourceHanSerif',
                fontSize: 25,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      body: list,
    );
  }
}
