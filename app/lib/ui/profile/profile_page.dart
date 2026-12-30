import 'package:material_ui/material_ui.dart';

import '../../data/cache/cache_manager.dart';
import '../../data/db/app_database.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../account/account_center_page.dart';
import '../settings/settings_page.dart';
import '../sources/sources_page.dart';

/// "我的" tab: clean personal archive hub housing Account Center, Book Sources, and Settings.
class ProfilePage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '我的',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 10,
              ),
              leading: const Icon(Icons.account_box_outlined, size: 30),
              title: const Text(
                '书源账号中心',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('多书源账号切换、每日签到、查看积分与云书架同步'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => AccountCenterPage(
                    db: db,
                    engine: sourceEngine,
                    onShelfChanged: onDataChanged,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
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
                  builder: (context) => SourcesPage(db: db),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              leading: const Icon(Icons.tune_rounded, size: 26),
              title: const Text(
                '设置',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('云收藏同步开关、缓存空间上限治理与 WebDAV 双端同步'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => SettingsPage(
                    db: db,
                    cacheManager: cacheManager,
                    syncManager: syncManager,
                    onDataSynced: onDataChanged,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
