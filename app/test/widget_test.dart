import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:light_novel_reader/data/cache/cache_manager.dart';
import 'package:light_novel_reader/data/db/app_database.dart';
import 'package:light_novel_reader/data/local/local_book_importer.dart';
import 'package:light_novel_reader/data/source/book_source_engine.dart';
import 'package:light_novel_reader/data/sync/webdav_sync_service.dart';
import 'package:light_novel_reader/main.dart';

void main() {
  sqfliteFfiInit();

  testWidgets('HomeShell renders 4 navigation tabs and empty bookshelf', (
    WidgetTester tester,
  ) async {
    late AppDatabase db;
    late Directory cacheDir;
    await tester.runAsync(() async {
      db = await AppDatabase.openAt(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      cacheDir = await Directory.systemTemp.createTemp('lnr_widget_cache_');
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await db.close();
        if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
      });
    });

    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );
    await tester.pumpWidget(
      LightNovelReaderApp(
        db: db,
        importer: LocalBookImporter(db: db),
        cacheManager: cacheManager,
        sourceEngine: BookSourceEngine(db: db, cacheManager: cacheManager),
        syncManager: SyncManager(db: db),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();

    expect(find.text('书架'), findsWidgets);
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('书源'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('书架还是空的'), findsOneWidget);
  });
}
