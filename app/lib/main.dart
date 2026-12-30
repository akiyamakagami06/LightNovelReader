import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'data/cache/cache_manager.dart';
import 'data/db/app_database.dart';
import 'data/local/local_book_importer.dart';
import 'data/source/book_source_engine.dart';
import 'data/source/builtin_sources.dart';
import 'data/sync/webdav_sync_service.dart';
import 'ui/discover/webview_html_fetcher.dart';
import 'ui/home_shell.dart';
import 'ui/theme/app_theme.dart';
import 'ui/widgets/sakura_tap_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep decoded image memory bounded on iOS & Android from day one.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
  final db = await AppDatabase.openDefault();
  await AppThemeController.load(db);
  await BuiltinBookSources.seedIfEmpty(db);
  final importer = LocalBookImporter(db: db);
  final cacheManager = CacheManager(db: db);
  final isMobile = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final webFetcher = isMobile ? WebViewHtmlFetcher() : null;
  final sourceEngine = BookSourceEngine(
    db: db,
    cacheManager: cacheManager,
    browserHtmlFallback: webFetcher?.fetch,
  );
  final syncManager = SyncManager(db: db);
  runApp(
    LightNovelReaderApp(
      db: db,
      importer: importer,
      cacheManager: cacheManager,
      sourceEngine: sourceEngine,
      syncManager: syncManager,
      webFetcher: webFetcher,
    ),
  );
}

class LightNovelReaderApp extends StatelessWidget {
  const LightNovelReaderApp({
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
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemeSettings>(
      valueListenable: AppThemeController.notifier,
      builder: (context, themeSettings, _) {
        return MaterialApp(
          title: '轻小说阅读器',
          debugShowCheckedModeBanner: false,
          themeMode: themeSettings.themeMode,
          theme: AppThemeController.buildTheme(themeSettings, Brightness.light),
          darkTheme: AppThemeController.buildTheme(
            themeSettings,
            Brightness.dark,
          ),
          builder: (context, child) =>
              SakuraTapOverlay(child: child ?? const SizedBox.shrink()),
          home: HomeShell(
            db: db,
            importer: importer,
            cacheManager: cacheManager,
            sourceEngine: sourceEngine,
            syncManager: syncManager,
            webFetcher: webFetcher,
          ),
        );
      },
    );
  }
}
