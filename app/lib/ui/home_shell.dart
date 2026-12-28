import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/cache/cache_manager.dart';
import '../data/db/app_database.dart';
import '../data/local/local_book_importer.dart';
import '../data/source/book_source_engine.dart';
import '../data/sync/webdav_sync_service.dart';
import 'bookshelf/bookshelf_page.dart';
import 'discover/discover_page.dart';
import 'settings/settings_page.dart';
import 'sources/sources_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.db,
    required this.importer,
    required this.cacheManager,
    required this.sourceEngine,
    required this.syncManager,
  });

  final AppDatabase db;
  final LocalBookImporter importer;
  final CacheManager cacheManager;
  final BookSourceEngine sourceEngine;
  final SyncManager syncManager;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  int _shelfRefreshVersion = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_syncInBackground());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncInBackground());
    }
  }

  Future<void> _syncInBackground() async {
    final synced = await widget.syncManager.syncSilentlyIfEnabled();
    if (synced && mounted) {
      setState(() => _shelfRefreshVersion++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      BookshelfPage(
        key: ValueKey('shelf-$_shelfRefreshVersion'),
        db: widget.db,
        importer: widget.importer,
        sourceEngine: widget.sourceEngine,
        syncManager: widget.syncManager,
      ),
      DiscoverPage(
        db: widget.db,
        engine: widget.sourceEngine,
        onShelfChanged: () => setState(() => _shelfRefreshVersion++),
      ),
      SourcesPage(db: widget.db),
      SettingsPage(
        cacheManager: widget.cacheManager,
        syncManager: widget.syncManager,
        onDataSynced: () => setState(() => _shelfRefreshVersion++),
      ),
    ];

    return Scaffold(
      body: IndexedStack(index: _index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.auto_stories_outlined),
            selectedIcon: Icon(Icons.auto_stories_rounded),
            label: '书架',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore_rounded),
            label: '发现',
          ),
          NavigationDestination(
            icon: Icon(Icons.extension_outlined),
            selectedIcon: Icon(Icons.extension_rounded),
            label: '书源',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: '设置',
          ),
        ],
      ),
    );
  }
}
