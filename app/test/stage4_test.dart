import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:light_novel_reader/data/db/app_database.dart';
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
}
