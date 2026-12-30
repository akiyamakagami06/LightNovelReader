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
import 'reader/reader_page.dart';
import 'settings/haptics_service.dart';
import 'theme/app_theme.dart';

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

  Future<void> _quickContinueReading() async {
    AppHaptics.button();
    final items = await widget.db.getShelfItems();
    if (!mounted) return;
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('书架还是空的，先导入本地书或去「发现」加入一本吧')),
      );
      return;
    }
    final sorted = [...items]..sort((a, b) {
      final ta = a.progress?.updatedAt ?? a.book.updatedAt;
      final tb = b.progress?.updatedAt ?? b.book.updatedAt;
      return tb.compareTo(ta);
    });
    final target = sorted.first;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ReaderPage(
          db: widget.db,
          book: target.book,
          sourceEngine: widget.sourceEngine,
          syncManager: widget.syncManager,
        ),
      ),
    );
    if (mounted) {
      setState(() => _shelfRefreshVersion++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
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
        minimum: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        child: ValueListenableBuilder<HapticMotionSettings>(
          valueListenable: AppHaptics.notifier,
          builder: (context, fx, _) {
            final blur = fx.lowPerformanceMode ? 0.0 : fx.glassBlur;
            final dockRow = Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: _DockTabButton(
                      icon: _index == 0
                          ? Icons.auto_stories_rounded
                          : Icons.auto_stories_outlined,
                      label: '书架',
                      selected: _index == 0,
                      onTap: () {
                        if (_index != 0) AppHaptics.button();
                        setState(() => _index = 0);
                      },
                    ),
                  ),
                  Expanded(
                    child: _DockTabButton(
                      icon: _index == 1
                          ? Icons.explore_rounded
                          : Icons.explore_outlined,
                      label: '发现',
                      selected: _index == 1,
                      onTap: () {
                        if (_index != 1) AppHaptics.button();
                        setState(() => _index = 1);
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  // Apple Music / Hi-Fi inspired quick-resume pill button
                  Material(
                    color: cs.primary,
                    borderRadius: BorderRadius.circular(14),
                    elevation: fx.lowPerformanceMode ? 0 : 2,
                    shadowColor: cs.primary.withValues(alpha: 0.35),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _quickContinueReading,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_arrow_rounded,
                              size: 17,
                              color: cs.onPrimary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '续读',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: cs.onPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: _DockTabButton(
                      icon: _index == 2
                          ? Icons.person_rounded
                          : Icons.person_outline_rounded,
                      label: '我的',
                      selected: _index == 2,
                      onTap: () {
                        if (_index != 2) AppHaptics.button();
                        setState(() => _index = 2);
                      },
                    ),
                  ),
                ],
              ),
            );

            return Container(
              decoration: BoxDecoration(
                color: tokens.navSurface.withValues(alpha: fx.glassOpacity),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: tokens.navBorderColor.withValues(
                    alpha: isDark ? 0.55 : 0.9,
                  ),
                ),
                boxShadow: fx.lowPerformanceMode
                    ? const []
                    : [
                        BoxShadow(
                          color: tokens.cardShadowColor,
                          blurRadius: tokens.cardShadowBlur,
                          offset: const Offset(0, 6),
                        ),
                      ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: blur > 0.5
                    ? BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                        child: dockRow,
                      )
                    : dockRow,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DockTabButton extends StatelessWidget {
  const _DockTabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = selected ? cs.primary : cs.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
