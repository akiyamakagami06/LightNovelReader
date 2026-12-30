import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:light_novel_reader/data/cache/cache_manager.dart';
import 'package:light_novel_reader/data/db/app_database.dart';
import 'package:light_novel_reader/data/source/book_source_engine.dart';
import 'package:light_novel_reader/data/source/book_source_rule.dart';
import 'package:light_novel_reader/data/source/builtin_sources.dart';

void main() {
  sqfliteFfiInit();

  test('Builtin Wenku8 and Linovel templates seed cleanly and round-trip actions', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(db.close);

    await BuiltinBookSources.seedIfEmpty(db);
    final sources = await db.getBookSources();
    expect(sources.length, 2);
    expect(sources.map((s) => s.id), containsAll(['wenku8_web', 'linovel_web']));

    final wenku = sources.firstWhere((s) => s.id == 'wenku8_web');
    final reparsed = BookSourceRule.fromJsonString(wenku.ruleJson);
    expect(reparsed.charset, 'gbk');
    expect(reparsed.bookActions.length, 4);
    final linovel = sources.firstWhere((s) => s.id == 'linovel_web');
    expect(BookSourceRule.fromJsonString(linovel.ruleJson).accountActions, isNotEmpty);
    expect(
      reparsed.bookActions.first.resolveUrl(
        bookUrl: 'https://www.wenku8.net/book/3835.htm',
      ),
      'https://www.wenku8.net/modules/article/reviews.php?aid=3835',
    );
  });

  test('BookSourceEngine runs GBK search, TOC, content, image and cache hit', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_source_test_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final source = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    var chapterHits = 0;
    final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/search.php')) {
        const html = '''
        <html><body><div id="content"><table class="grid"><tr><td>
          <div>
            <b><a href="/book/1001.htm">败犬女主太多了！</a></b>
            <img src="/cover/1001.jpg"/>
            <div><p>作者:雨森焚火</p><p>分类</p><p>青春恋爱轻小说。</p></div>
          </div>
        </td></tr></table></div></body></html>''';
        return http.Response.bytes(
          gbk.encode(html),
          200,
          headers: {'content-type': 'text/html; charset=gbk'},
        );
      }
      if (path == '/book/1001.htm') {
        const html = '''
        <html><body><div id="content">
          <table><tr><td><span><b>败犬女主太多了！</b></span><img src="/cover/1001.jpg"/></td></tr></table>
          <span style="font-size:14px">简介正文。</span>
          <a href="/novel/1/1001/index.htm">小说目录</a>
        </div></body></html>''';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      if (path == '/novel/1/1001/index.htm') {
        const html = '''
        <html><body><table class="css">
          <tr><td class="vcss">第一卷</td></tr>
          <tr><td><a href="101.htm">序章</a></td><td><a href="102.htm">第一章</a></td></tr>
        </table></body></html>''';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      if (path == '/novel/1/1001/101.htm') {
        chapterHits++;
        const html = '''
        <html><body><div id="content">
          <ul id="contentdp">广告水印</ul>
          <p>夏日微风吹过教室。</p>
          <div><img src="https://img.example.com/p1.png"/></div>
          <p>故事开始了。</p>
        </div></body></html>''';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      if (request.url.toString() == 'https://img.example.com/p1.png') {
        return http.Response.bytes(fakePng, 200);
      }
      return http.Response('Not Found', 404);
    });

    final engine = BookSourceEngine(
      db: db,
      cacheManager: cacheManager,
      client: mockClient,
    );

    final results = await engine.search(source, '败犬');
    expect(results.length, 1);
    expect(results.first.title, '败犬女主太多了！');
    expect(results.first.bookUrl, 'https://www.wenku8.net/book/1001.htm');

    final detail = await engine.fetchDetailAndToc(source, results.first);
    expect(detail.chapters.length, 2);
    expect(detail.chapters[0].volumeName, '第一卷');
    expect(detail.chapters[0].title, '序章');

    await db.upsertBook(detail.book);
    await db.replaceChapters(detail.book.id, detail.chapters);

    // First fetch hits mock network and caches to Caches directory.
    final text1 = await engine.fetchChapterContent(
      detail.book,
      detail.chapters.first,
    );
    expect(text1, isNot(contains('广告水印')));
    expect(text1, contains('夏日微风吹过教室。'));
    expect(text1, contains('[IMG:https://img.example.com/p1.png]'));
    expect(chapterHits, 1);

    // Second fetch MUST come from CacheManager without another HTTP call.
    final text2 = await engine.fetchChapterContent(
      detail.book,
      detail.chapters.first,
    );
    expect(text2, text1);
    expect(chapterHits, 1);

    // Illustration fetch also caches inside CacheManager.
    final img = await engine.fetchIllustrationBytes(
      'https://img.example.com/p1.png',
      sourceId: source.id,
    );
    expect(img, fakePng);
    expect(await cacheManager.cachedFileCount(), 2);
  });

  test('BookSourceEngine supports login cookie persistence and discover feeds', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_login_test_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final source = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    String? seenCookie;
    final mockClient = MockClient((request) async {
      if (request.url.path.endsWith('/login.php')) {
        return http.Response.bytes(
          gbk.encode('登录成功'),
          200,
          headers: {
            'set-cookie': 'jieqiUserInfo=abc123; path=/, PHPSESSID=xyz789; path=/',
          },
        );
      }
      if (request.url.path.endsWith('/toplist.php')) {
        seenCookie = request.headers['Cookie'];
        const html = '''
        <html><body><div id="content"><table class="grid"><tr><td>
          <div>
            <b><a href="/book/2002.htm">邻家天使</a></b>
            <img src="/cover/2002.jpg"/>
            <div><p>作者:佐伯</p><p>分类</p><p>校园恋爱日常。</p></div>
          </div>
        </td></tr></table></div></body></html>''';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      return http.Response('Not Found', 404);
    });

    final engine = BookSourceEngine(
      db: db,
      cacheManager: cacheManager,
      client: mockClient,
    );

    final cookie = await engine.loginWithPassword(
      source: source,
      username: 'tester',
      password: 'pw',
    );
    expect(cookie, contains('jieqiUserInfo=abc123'));
    expect(await engine.hasCookie(source.id), isTrue);

    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final feedBooks = await engine.fetchDiscover(
      source,
      rule.discoverFeeds['最新更新']!,
    );
    expect(seenCookie, contains('jieqiUserInfo=abc123'));
    expect(feedBooks.length, 1);
    expect(feedBooks.first.title, '邻家天使');
  });

  test('BookSourceEngine falls back to browserHtmlFallback on HTTP 403', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_fallback_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final source = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    final mockClient = MockClient(
      (_) async => http.Response('Just a moment... Cloudflare', 403),
    );

    var fallbackCalled = false;
    final engine = BookSourceEngine(
      db: db,
      cacheManager: cacheManager,
      client: mockClient,
      browserHtmlFallback: (uri) async {
        fallbackCalled = true;
        return (
          url: uri.toString(),
          html: '''
          <html><body><div id="content"><table class="grid"><tr><td>
            <div>
              <b><a href="/book/3003.htm">无职转生</a></b>
              <img src="/cover/3003.jpg"/>
              <div><p>作者:理不尽</p><p>分类</p><p>异世界转生。</p></div>
            </div>
          </td></tr></table></div></body></html>''',
        );
      },
    );

    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final books = await engine.fetchDiscover(
      source,
      rule.discoverFeeds['最新更新']!,
    );
    expect(fallbackCalled, isTrue);
    expect(books.length, 1);
    expect(books.first.title, '无职转生');
  });

  test('BookSourceEngine falls back to browserHtmlFallback on SocketException', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_sock_fallback_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final source = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    final mockClient = MockClient(
      (_) async => throw const SocketException('Software caused connection abort'),
    );

    var fallbackCalled = false;
    final engine = BookSourceEngine(
      db: db,
      cacheManager: cacheManager,
      client: mockClient,
      browserHtmlFallback: (uri) async {
        fallbackCalled = true;
        return (
          url: uri.toString(),
          html: '''
          <html><body><div id="content">
            <table><tr><td><span><b>宫廷魔导师</b></span><img data-src="https://img.example.com/c.jpg"/></td></tr></table>
            <table class="css">
              <tr><td class="vcss">第一卷</td></tr>
              <tr><td><a href="1.htm">第一章</a></td></tr>
            </table>
          </div></body></html>''',
        );
      },
    );

    final detail = await engine.fetchDetailAndToc(
      source,
      const RemoteBookSummary(
        sourceId: 'wenku8_web',
        title: '宫廷魔导师',
        bookUrl: 'https://www.wenku8.net/book/3835.htm',
      ),
    );
    expect(fallbackCalled, isTrue);
    expect(detail.book.coverUrl, 'https://img.example.com/c.jpg');
    expect(detail.chapters.length, 1);
  });

  test('BookSourceEngine syncRemoteShelf parses Wenku8 bookcase into local shelf', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_shelf_sync_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final source = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    final mockClient = MockClient((request) async {
      if (request.url.path.endsWith('/bookcase.php')) {
        const html = '''
        <html><body><table class="grid">
          <tr>
            <td><a href="/book/2930.htm">弹珠汽水瓶里的千岁同学</a></td>
            <td><a href="/modules/article/articleinfo.php?id=3835">被放逐的宫廷魔导师</a></td>
          </tr>
        </table></body></html>''';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      return http.Response('Not Found', 404);
    });

    final engine = BookSourceEngine(
      db: db,
      cacheManager: cacheManager,
      client: mockClient,
    );

    final count = await engine.syncRemoteShelf(source);
    expect(count, 2);

    final shelf = await db.getShelfBooks();
    expect(shelf.length, 2);
    expect(
      shelf.map((b) => b.title),
      containsAll(['弹珠汽水瓶里的千岁同学', '被放逐的宫廷魔导师']),
    );
    expect(
      shelf.firstWhere((b) => b.title == '被放逐的宫廷魔导师').coverUrl,
      'https://img.wenku8.com/image/3/3835/3835s.jpg',
    );
  });
}
