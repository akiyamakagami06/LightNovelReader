import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:light_novel_reader/data/db/app_database.dart';
import 'package:light_novel_reader/data/local/local_book_importer.dart';
import 'package:light_novel_reader/data/local/txt_parser.dart';
import 'package:light_novel_reader/data/models.dart';
import 'package:light_novel_reader/data/sync/sync_models.dart';
import 'package:light_novel_reader/data/sync/webdav_sync_service.dart';

void main() {
  sqfliteFfiInit();

  test('mergeSyncSnapshots keeps newest progress per book across Android and iOS', () {
    final androidSnapshot = SyncSnapshot(
      deviceId: 'android',
      updatedAt: 2000,
      books: const [
        Book(id: 'b1', sourceId: 'wenku8_web', title: '书A', updatedAt: 1000),
      ],
      progress: const {
        'b1': ReadingProgress(
          bookId: 'b1',
          chapterIndex: 10,
          chapterTitle: '第十章',
          updatedAt: 2000,
        ),
      },
      bookmarks: const [],
      sources: const [],
    );

    final iosSnapshot = SyncSnapshot(
      deviceId: 'ios',
      updatedAt: 3000,
      books: const [
        Book(id: 'b1', sourceId: 'wenku8_web', title: '书A', updatedAt: 1000),
        Book(id: 'b2', sourceId: 'wenku8_web', title: '书B', updatedAt: 3000),
      ],
      progress: const {
        // Older progress on iOS must NOT overwrite Android's newer ch 10.
        'b1': ReadingProgress(
          bookId: 'b1',
          chapterIndex: 3,
          chapterTitle: '第三章',
          updatedAt: 1500,
        ),
        'b2': ReadingProgress(
          bookId: 'b2',
          chapterIndex: 5,
          chapterTitle: '第五章',
          updatedAt: 3000,
        ),
      },
      bookmarks: const [],
      sources: const [],
    );

    final merged = mergeSyncSnapshots(
      androidSnapshot,
      iosSnapshot,
      deviceId: 'android',
      nowMs: 4000,
    );

    expect(merged.books.length, 2);
    expect(merged.progress['b1']?.chapterIndex, 10);
    expect(merged.progress['b2']?.chapterIndex, 5);
  });

  test('Two devices sync books and reading progress over WebDAV cleanly', () async {
    final tempDir = await Directory.systemTemp.createTemp('lnr_two_dev_');
    final androidDb = await AppDatabase.openAt(
      p.join(tempDir.path, 'android.db'),
      factory: databaseFactoryFfi,
    );
    final iosDb = await AppDatabase.openAt(
      p.join(tempDir.path, 'ios.db'),
      factory: databaseFactoryFfi,
    );
    addTearDown(() async {
      await androidDb.close();
      await iosDb.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    // In-memory mock WebDAV server shared by Android and iOS devices.
    List<int>? remoteBytes;
    final mockWebDav = MockClient((request) async {
      final auth = request.headers['Authorization'];
      final expected = 'Basic ${base64Encode(utf8.encode('user:secret'))}';
      if (auth != expected) return http.Response('Unauthorized', 401);

      if (request.method == 'GET') {
        if (remoteBytes == null) return http.Response('Not Found', 404);
        return http.Response.bytes(remoteBytes!, 200);
      }
      if (request.method == 'PUT') {
        remoteBytes = request.bodyBytes;
        return http.Response('', 201);
      }
      return http.Response('Method Not Allowed', 405);
    });

    const config = WebDavConfig(
      enabled: true,
      baseUrl: 'https://dav.example.com/LightNovelReader',
      username: 'user',
      password: 'secret',
    );

    final androidSync = SyncManager(db: androidDb, client: mockWebDav);
    final iosSync = SyncManager(db: iosDb, client: mockWebDav);
    await androidSync.saveConfig(config);
    await iosSync.saveConfig(config);

    // 1. Android adds a book and reads to chapter 3, then syncs.
    await androidDb.upsertBook(
      const Book(
        id: 'wenku8_web:book1',
        sourceId: 'wenku8_web',
        title: '双端同步测试书',
        updatedAt: 1000,
      ),
    );
    await androidDb.upsertProgress(
      const ReadingProgress(
        bookId: 'wenku8_web:book1',
        chapterIndex: 3,
        chapterTitle: '第三章',
        updatedAt: 1100,
      ),
    );
    await androidSync.syncNow();

    // 2. iOS starts empty, syncs, and receives the book + chapter 3 progress!
    await iosSync.syncNow();
    expect((await iosDb.getBook('wenku8_web:book1'))?.title, '双端同步测试书');
    expect((await iosDb.getProgress('wenku8_web:book1'))?.chapterIndex, 3);

    // 3. iOS reads ahead to chapter 7 and syncs -> Android syncs and jumps to chapter 7!
    await iosDb.upsertProgress(
      const ReadingProgress(
        bookId: 'wenku8_web:book1',
        chapterIndex: 7,
        chapterTitle: '第七章',
        updatedAt: 2000,
      ),
    );
    await iosSync.syncNow();
    await androidSync.syncNow();
    expect((await androidDb.getProgress('wenku8_web:book1'))?.chapterIndex, 7);
  });

  test('upsertBook preserves chapters and reading progress without cascade wipe', () async {
    final tempDir = await Directory.systemTemp.createTemp('lnr_upsert_');
    final db = await AppDatabase.openAt(
      p.join(tempDir.path, 'app.db'),
      factory: databaseFactoryFfi,
    );
    addTearDown(() async {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final importer = LocalBookImporter(
      db: db,
      storageRootProvider: () async => tempDir,
    );
    final book = await importer.importBytes(
      fileName: '正文保活测试.txt',
      bytes: Uint8List.fromList(
        utf8.encode('第一章 开篇\n这里是第一章正文。\n\n第二章 继续\n这里是第二章正文。'),
      ),
    );
    await db.upsertProgress(
      ReadingProgress(
        bookId: book.id,
        chapterIndex: 1,
        charOffset: 42,
        chapterTitle: '第二章 继续',
        updatedAt: 5000,
      ),
    );

    // Updating book metadata must NOT wipe chapters or reading progress.
    await db.upsertBook(book.copyWith(intro: '更新了简介', updatedAt: 6000));

    final chapters = await db.getChapters(book.id);
    final progress = await db.getProgress(book.id);
    expect(chapters.length, 2);
    expect(await File(chapters.first.cachedPath).readAsString(), contains('第一章正文'));
    expect(progress?.chapterIndex, 1);
    expect(progress?.charOffset, 42);
  });

  test('WebDAV sync strips legacy local books and keeps deleted books deleted', () async {
    final tempDir = await Directory.systemTemp.createTemp('lnr_del_sync_');
    final db = await AppDatabase.openAt(
      p.join(tempDir.path, 'dev.db'),
      factory: databaseFactoryFfi,
    );
    addTearDown(() async {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    // Seed a legacy remote snapshot that still contains a local book + an online book.
    List<int>? remoteBytes = utf8.encode(
      const SyncSnapshot(
        deviceId: 'old_device',
        updatedAt: 1000,
        books: [
          Book(
            id: 'local:deadbeef',
            sourceId: 'local',
            title: '旧版残留本地书',
            updatedAt: 1000,
          ),
          Book(
            id: 'wenku8_web:online1',
            sourceId: 'wenku8_web',
            title: '在线测试书',
            updatedAt: 1000,
          ),
        ],
        progress: {},
        bookmarks: [],
        sources: [],
      ).encodeJson(),
    );

    final mockWebDav = MockClient((request) async {
      if (request.method == 'GET') {
        return http.Response.bytes(remoteBytes!, 200);
      }
      if (request.method == 'PUT') {
        remoteBytes = request.bodyBytes;
        return http.Response('', 201);
      }
      return http.Response('Method Not Allowed', 405);
    });

    final sync = SyncManager(db: db, client: mockWebDav);
    await sync.saveConfig(
      const WebDavConfig(
        enabled: true,
        baseUrl: 'https://dav.example.com/LNR',
        username: 'u',
        password: 'p',
      ),
    );

    // 1. First sync pulls online book and strips legacy local book from cloud.
    await sync.syncNow();
    final shelfAfterFirst = await db.getShelfBooks();
    expect(shelfAfterFirst.any((b) => b.id == 'local:deadbeef'), isFalse);
    expect(shelfAfterFirst.any((b) => b.id == 'wenku8_web:online1'), isTrue);

    // 2. Delete the online book locally -> sync again -> must NOT resurrect!
    final importer = LocalBookImporter(
      db: db,
      storageRootProvider: () async => tempDir,
    );
    await importer.removeBookAndFiles(shelfAfterFirst.first);
    await sync.syncNow();

    final shelfAfterDelete = await db.getShelfBooks();
    expect(shelfAfterDelete, isEmpty);
  });

  test('TxtParser decodes GBK-encoded Chinese novels cleanly', () {
    const sample = '第一卷\r\n第一章 相遇\r\n在樱花飘落的坂道上，少年停下了脚步。';
    final gbkBytes = Uint8List.fromList(gbk.encode(sample));
    final parsed = TxtParser.parse(fileName: '樱花测试.txt', bytes: gbkBytes);
    expect(parsed.chapters.length, 1);
    expect(parsed.chapters.first.title, '第一章 相遇');
    expect(parsed.chapters.first.content, contains('在樱花飘落的坂道上'));
  });

  test('Local book removal with keepProgress preserves progress on re-import', () async {
    final tempDir = await Directory.systemTemp.createTemp('lnr_keep_prog_');
    final db = await AppDatabase.openAt(
      p.join(tempDir.path, 'app.db'),
      factory: databaseFactoryFfi,
    );
    addTearDown(() async {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final importer = LocalBookImporter(
      db: db,
      storageRootProvider: () async => tempDir,
    );
    final rawBytes = Uint8List.fromList(
      utf8.encode('第一章 起始\n正文一。\n\n第二章 延续\n正文二。'),
    );
    final book = await importer.importBytes(
      fileName: '进度保留.txt',
      bytes: rawBytes,
    );
    await db.upsertProgress(
      ReadingProgress(
        bookId: book.id,
        chapterIndex: 1,
        charOffset: 18,
        chapterTitle: '第二章 延续',
        updatedAt: 9000,
      ),
    );

    await importer.removeBookAndFiles(book, keepProgress: true);
    expect(await db.getShelfBooks(), isEmpty);
    expect(await Directory(book.localPath).exists(), isFalse);

    // Re-importing the same TXT restores it to shelf with previous progress intact.
    final reimported = await importer.importBytes(
      fileName: '进度保留.txt',
      bytes: rawBytes,
    );
    final restoredProgress = await db.getProgress(reimported.id);
    expect((await db.getShelfBooks()).length, 1);
    expect(restoredProgress?.chapterIndex, 1);
    expect(restoredProgress?.charOffset, 18);
  });

  test('Offline conflict prefers further progress; non-conflict prefers latest time', () {
    // Case 1: Both Android and iOS read the SAME book offline after lastSyncAt (1000).
    // Android reached ch 10 at t=2000; iOS reached ch 5 at t=3000 -> ch 10 must win!
    final androidOffline = SyncSnapshot(
      deviceId: 'android',
      updatedAt: 2000,
      books: const [
        Book(id: 'b1', sourceId: 'wenku8_web', title: '冲突测试书', updatedAt: 1000),
      ],
      progress: const {
        'b1': ReadingProgress(
          bookId: 'b1',
          chapterIndex: 10,
          charOffset: 100,
          chapterTitle: '第十章',
          updatedAt: 2000,
        ),
      },
      bookmarks: const [],
      sources: const [],
    );
    final iosOffline = SyncSnapshot(
      deviceId: 'ios',
      updatedAt: 3000,
      books: const [
        Book(id: 'b1', sourceId: 'wenku8_web', title: '冲突测试书', updatedAt: 1000),
      ],
      progress: const {
        'b1': ReadingProgress(
          bookId: 'b1',
          chapterIndex: 5,
          charOffset: 20,
          chapterTitle: '第五章',
          updatedAt: 3000,
        ),
      },
      bookmarks: const [],
      sources: const [],
    );
    final conflictMerged = mergeSyncSnapshots(
      androidOffline,
      iosOffline,
      deviceId: 'android',
      lastSyncAt: 1000,
    );
    expect(conflictMerged.progress['b1']?.chapterIndex, 10);
    expect(conflictMerged.progress['b1']?.updatedAt, 3000);

    // Case 2: No conflict (Android already synced at t=2000 <= lastSyncAt=2500;
    // iOS intentionally jumped back to ch 1 at t=3000) -> latest timestamp (ch 1) wins!
    final nonConflictMerged = mergeSyncSnapshots(
      androidOffline,
      SyncSnapshot(
        deviceId: 'ios',
        updatedAt: 3000,
        books: iosOffline.books,
        progress: const {
          'b1': ReadingProgress(
            bookId: 'b1',
            chapterIndex: 1,
            charOffset: 0,
            chapterTitle: '第一章',
            updatedAt: 3000,
          ),
        },
        bookmarks: const [],
        sources: const [],
      ),
      deviceId: 'android',
      lastSyncAt: 2500,
    );
    expect(nonConflictMerged.progress['b1']?.chapterIndex, 1);
  });

  test('checkRemoteNewerProgress detects another device progress and skips same device', () async {
    final tempDir = await Directory.systemTemp.createTemp('lnr_remote_jump_');
    final db = await AppDatabase.openAt(
      p.join(tempDir.path, 'app.db'),
      factory: databaseFactoryFfi,
    );
    addTearDown(() async {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final remoteJson = const SyncSnapshot(
      deviceId: 'other_iphone',
      updatedAt: 5000,
      books: [
        Book(id: 'wenku8_web:b1', sourceId: 'wenku8_web', title: '测试书', updatedAt: 1000),
      ],
      progress: {
        'wenku8_web:b1': ReadingProgress(
          bookId: 'wenku8_web:b1',
          chapterIndex: 12,
          charOffset: 240,
          chapterTitle: '第十二章',
          updatedAt: 5000,
        ),
      },
      bookmarks: [],
      sources: [],
    ).encodeJson();

    final mockWebDav = MockClient((request) async {
      return http.Response.bytes(utf8.encode(remoteJson), 200);
    });

    final sync = SyncManager(db: db, client: mockWebDav);
    await sync.saveConfig(
      const WebDavConfig(
        enabled: true,
        baseUrl: 'https://dav.example.com/LNR',
        username: 'u',
        password: 'p',
        lastSyncAt: 1000,
      ),
    );

    final candidate = await sync.checkRemoteNewerProgress(
      'wenku8_web:b1',
      localChapterIndex: 4,
      localCharOffset: 0,
    );
    expect(candidate, isNotNull);
    expect(candidate?.chapterIndex, 12);
    expect(candidate?.chapterTitle, '第十二章');

    // Already at the exact same spot -> no prompt needed.
    final sameSpot = await sync.checkRemoteNewerProgress(
      'wenku8_web:b1',
      localChapterIndex: 12,
      localCharOffset: 245,
    );
    expect(sameSpot, isNull);
  });
}
