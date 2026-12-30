import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../data/cache/cache_manager.dart';
import '../data/db/app_database.dart';
import '../data/local/local_book_importer.dart';
import '../data/source/book_source_engine.dart';
import '../data/sync/webdav_sync_service.dart';
import 'bookshelf/bookshelf_page.dart';
import 'discover/discover_page.dart';
import 'discover/webview_html_fetcher.dart';
import 'profile/profile_page.dart';
import 'settings/haptics_service.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.db,
    required this.importer,
    required this.cacheManager,
    required this.sourceEngine,
    required this.syncManager,
    this.webFetcher,
  });

  final AppDatabase db;
  final LocalBookImporter importer;
  final CacheManager cacheManager;
  final BookSourceEngine sourceEngine;
  final SyncManager syncManager;
  final WebViewHtmlFetcher? webFetcher;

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
    unawaited(AppHaptics.load(widget.db));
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
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
        syncManager: widget.syncManager,
        onShelfChanged: () => setState(() => _shelfRefreshVersion++),
      ),
      ProfilePage(
        db: widget.db,
        cacheManager: widget.cacheManager,
        sourceEngine: widget.sourceEngine,
        syncManager: widget.syncManager,
        onDataChanged: () => setState(() => _shelfRefreshVersion++),
      ),
    ];

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          IndexedStack(index: _index, children: pages),
          if (widget.webFetcher != null)
            Positioned(
              left: 0,
              top: 0,
              child: widget.webFetcher!.buildHostWidget(),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: ValueListenableBuilder<HapticMotionSettings>(
          valueListenable: AppHaptics.notifier,
          builder: (context, fx, _) {
            final blur = fx.lowPerformanceMode ? 0.0 : fx.glassBlur;
            final navBar = NavigationBar(
              height: 64,
              backgroundColor: Colors.transparent,
              elevation: 0,
              selectedIndex: _index,
              onDestinationSelected: (i) {
                if (i != _index) AppHaptics.button();
                setState(() => _index = i);
              },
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
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: '我的',
                ),
              ],
            );

            return Container(
              decoration: BoxDecoration(
                color: (isDark
                        ? scheme.surfaceContainerHigh
                        : const Color(0xFFFFFDFA))
                    .withValues(alpha: fx.glassOpacity),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: isDark
                      ? scheme.outlineVariant.withValues(alpha: 0.4)
                      : const Color(0xFFE6DEC9),
                ),
                boxShadow: fx.lowPerformanceMode
                    ? const []
                    : [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.28 : 0.07,
                          ),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: blur > 0.5
                    ? BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                        child: navBar,
                      )
                    : navBar,
              ),
            );
          },
        ),
      ),
    );
  }
}
