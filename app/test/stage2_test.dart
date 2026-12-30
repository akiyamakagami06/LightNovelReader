import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:light_novel_reader/data/cache/cache_manager.dart';
import 'package:light_novel_reader/data/db/app_database.dart';
import 'package:light_novel_reader/data/local/local_book_importer.dart';
import 'package:light_novel_reader/data/models.dart';
import 'package:light_novel_reader/ui/reader/reader_page.dart';
import 'package:light_novel_reader/ui/reader/reader_paginator.dart';
import 'package:light_novel_reader/ui/reader/reader_preferences.dart';

void main() {
  sqfliteFfiInit();

  test('CacheManager enforces LRU limit and clears all cache cleanly', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_lru_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    final manager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );
    // Set strict 1000-byte limit for deterministic LRU verification.
    await manager.setMaxBytes(1000);

    final t0 = DateTime(2026, 1, 1, 10, 0, 0);
    final t1 = DateTime(2026, 1, 1, 10, 1, 0);
    final t2 = DateTime(2026, 1, 1, 10, 2, 0);
    final t3 = DateTime(2026, 1, 1, 10, 3, 0);

    await manager.putBytes('ch1', Uint8List(450), timestamp: t0);
    await manager.putBytes('ch2', Uint8List(450), timestamp: t1);
    expect(await manager.totalCachedBytes(), 900);

    // Touch ch1 so ch2 becomes the least-recently-used file.
    expect(await manager.getBytes('ch1', touchTime: t2), isNotNull);

    // Writing ch3 (450 bytes) pushes total to 1350 > 1000 -> ch2 must be evicted!
    await manager.putBytes('ch3', Uint8List(450), timestamp: t3);

    expect(await manager.totalCachedBytes(), lessThanOrEqualTo(1000));
    expect(await manager.getBytes('ch2'), isNull);
    expect(await manager.getBytes('ch1'), isNotNull);
    expect(await manager.getBytes('ch3'), isNotNull);

    await manager.clearAll();
    expect(await manager.totalCachedBytes(), 0);
    expect(await manager.cachedFileCount(), 0);
  });

  test('ReaderSettings persists to SQLite app_settings', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(db.close);

    const custom = ReaderSettings(
      fontSize: 22,
      lineHeight: 2.0,
      paragraphSpacing: 16,
      horizontalPadding: 28,
      theme: ReaderThemePreset.darkInk,
      fontFamilyId: 'LXGWWenKai',
      pageTurnMode: ReaderPageTurnMode.slide,
      firstLineIndent: false,
      tapToTurnPage: false,
    );
    await custom.save(db);

    final loaded = await ReaderSettings.load(db);
    expect(loaded.fontSize, 22);
    expect(loaded.lineHeight, 2.0);
    expect(loaded.paragraphSpacing, 16);
    expect(loaded.horizontalPadding, 28);
    expect(loaded.theme, ReaderThemePreset.darkInk);
    expect(loaded.fontFamilyId, 'LXGWWenKai');
    expect(loaded.pageTurnMode, ReaderPageTurnMode.slide);
    expect(loaded.firstLineIndent, isFalse);
    expect(loaded.tapToTurnPage, isFalse);
  });

  testWidgets('ReaderPaginator splits long chapter into multiple viewport pages', (
    WidgetTester tester,
  ) async {
    final longParagraphs = List<String>.generate(
      24,
      (i) => '这是第 ${i + 1} 段轻小说测试正文，用来验证左右翻页模式下能够按照屏幕高度自动分页并且不丢字。',
    );
    final pages = ReaderPaginator.paginate(
      volumeName: '第一卷',
      chapterTitle: '第一章 分页测试',
      paragraphs: longParagraphs,
      bodyStyle: const TextStyle(fontSize: 18, height: 1.75),
      titleStyle: const TextStyle(fontSize: 22, height: 1.35),
      paragraphSpacing: 12,
      firstLineIndent: true,
      maxWidth: 320,
      maxHeight: 420,
    );
    expect(pages.length, greaterThan(2));
    expect(pages.first.blocks.first.isHeader, isTrue);
  });

  testWidgets('ReaderPage loads chapters, navigates next and saves progress', (
    WidgetTester tester,
  ) async {
    late AppDatabase db;
    late Directory tempDir;
    late Book book;
    await tester.runAsync(() async {
      db = await AppDatabase.openAt(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      tempDir = await Directory.systemTemp.createTemp('lnr_reader_');
      final importer = LocalBookImporter(
        db: db,
        storageRootProvider: () async => tempDir,
      );
      book = await importer.importBytes(
        fileName: '阅读测试.txt',
        bytes: Uint8List.fromList(
          utf8.encode('第一卷\n第一章 开端\n第一章正文内容。\n\n第二章 旅途\n第二章正文内容。'),
        ),
      );
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await db.close();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
    });

    await tester.pumpWidget(
      MaterialApp(home: ReaderPage(db: db, book: book)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('第一章 开端').evaluate().isNotEmpty) break;
    }

    expect(find.text('第一章 开端'), findsOneWidget);
    expect(find.textContaining('第一章正文内容。'), findsOneWidget);

    await tester.tap(find.text('下一章'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('第二章 旅途').evaluate().isNotEmpty) break;
    }

    expect(find.text('第二章 旅途'), findsOneWidget);
    expect(find.textContaining('第二章正文内容。'), findsOneWidget);

    ReadingProgress? saved;
    await tester.runAsync(() async {
      saved = await db.getProgress(book.id);
    });
    expect(saved?.chapterIndex, 1);
    expect(saved?.chapterTitle, '第二章 旅途');
  });
}
