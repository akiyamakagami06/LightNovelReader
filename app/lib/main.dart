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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Keep decoded image memory bounded on iOS & Android from day one.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 40 * 1024 * 1024;
  final db = await AppDatabase.openDefault();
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
    return MaterialApp(
      title: '轻小说阅读器',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4D6D6A),
          surface: const Color(0xFFF6F2E9),
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F2E9),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF6F2E9),
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFFFFFDFA),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFE8E1D3)),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7FA3A1),
          brightness: Brightness.dark,
        ),
      ),
      home: HomeShell(
        db: db,
        importer: importer,
        cacheManager: cacheManager,
        sourceEngine: sourceEngine,
        syncManager: syncManager,
        webFetcher: webFetcher,
      ),
    );
  }
}
