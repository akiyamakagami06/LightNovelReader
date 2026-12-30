import 'dart:io';

import 'package:charset/charset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:light_novel_reader/data/cache/cache_manager.dart';
import 'package:light_novel_reader/data/db/app_database.dart';
import 'package:light_novel_reader/data/source/book_source_engine.dart';
import 'package:light_novel_reader/data/source/builtin_sources.dart';
import 'package:light_novel_reader/data/source/wenku_native_service.dart';

void main() {
  sqfliteFfiInit();

  test('syncRemoteShelf parses readbookcase.php links and ignores delid links', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_bookcase_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final wenku = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    final mockClient = MockClient((request) async {
      if (request.url.path.endsWith('/bookcase.php')) {
        const html = '''
        <html><body><table class="grid">
          <tr>
            <td><a href="/modules/article/readbookcase.php?bid=692&aid=692">织田信奈的野望</a></td>
            <td><a href="/modules/article/bookcase.php?delid=692">移出书架</a></td>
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

    final count = await engine.syncRemoteShelf(wenku);
    expect(count, 1);
    final books = await db.getShelfBooks();
    expect(books.length, 1);
    expect(books.first.title, '织田信奈的野望');
    expect(books.first.coverUrl, 'https://img.wenku8.com/image/0/692/692s.jpg');
  });

  test('WenkuNativeService parses profile, vote, favorite and reviews cleanly', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_native_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final wenku = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/userdetail.php')) {
        const html = '''
        <html><body><table>
          <tr><td>用户ID：</td><td>2023753</td></tr>
          <tr><td>用户名：</td><td>samidarenagi</td></tr>
          <tr><td>等级：</td><td>新手上路</td></tr>
          <tr><td>现有积分：</td><td>27</td></tr>
          <tr><td>经验值：</td><td>27</td></tr>
        </table></body></html>''';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      if (path.endsWith('/uservote.php')) {
        const html =
            '<html><body><div class="blockcontent">推荐成功！感谢您的支持。如果您的浏览器没有自动跳转</div></body></html>';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      if (path.endsWith('/addbookcase.php')) {
        const html =
            '<html><body><div class="blockcontent">恭喜您，该书已经加入书架！</div></body></html>';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      if (path.endsWith('/reviews.php')) {
        const html = '''
        <html><body><table>
          <tr>
            <td><a href="/modules/article/reviewshow.php?rid=101">非常精彩的战国轻小说</a></td>
            <td>12/340</td>
            <td>读者甲</td>
            <td>2026-12-01</td>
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
    final native = WenkuNativeService(engine);

    final profile = await native.fetchProfile(wenku);
    expect(profile.uid, '2023753');
    expect(profile.username, 'samidarenagi');
    expect(profile.rank, '新手上路');
    expect(profile.score, '27');

    final voteMsg = await native.voteBook(wenku, 692);
    expect(voteMsg, contains('推荐成功'));

    final favMsg = await native.addToCloudShelf(wenku, 692);
    expect(favMsg, contains('加入书架'));

    final reviews = await native.fetchReviews(wenku, 692);
    expect(reviews.length, 1);
    expect(reviews.first.title, '非常精彩的战国轻小说');
    expect(reviews.first.author, '读者甲');
  });

  test('BookSourceEngine preserves HttpOnly WebView login flag across restarts', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_httponly_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );
    final engine = BookSourceEngine(db: db, cacheManager: cacheManager);

    expect(await engine.hasCookie('wenku8_web'), isFalse);
    // Simulate HttpOnly-only login where document.cookie returns empty string.
    await engine.saveCookie('wenku8_web', '', userAgent: 'MobileChrome');
    expect(await engine.hasCookie('wenku8_web'), isTrue);

    await engine.clearCookie('wenku8_web');
    expect(await engine.hasCookie('wenku8_web'), isFalse);
  });

  test('Wenku8 source is always ordered first and fetchReviewThread parses replies', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_thread_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final sources = await db.getBookSources();
    expect(sources.first.id, 'wenku8_web');

    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );
    final mockClient = MockClient((request) async {
      const html = '''
      <html><body><table>
        <tr>
          <td>酷儿加冰<br/>普通会员<br/>加入日期: 2010-02-13<br/>经验: 5498<br/>积分: 5498</td>
          <td>发表于 2026-11-04 19:15:31<br/>第一卷整理版非常好读。</td>
        </tr>
        <tr>
          <td>读者乙<br/>普通会员<br/>加入日期: 2024-05-01<br/>经验: 120<br/>积分: 120</td>
          <td>发表于 2026-11-05 08:20:00<br/>感谢分享！</td>
        </tr>
      </table></body></html>''';
      return http.Response.bytes(gbk.encode(html), 200);
    });

    final engine = BookSourceEngine(
      db: db,
      cacheManager: cacheManager,
      client: mockClient,
    );
    final posts = await WenkuNativeService(engine).fetchReviewThread(
      sources.first,
      'https://www.wenku8.net/modules/article/reviewshow.php?rid=101',
    );
    expect(posts.length, 2);
    expect(posts[0].author, '酷儿加冰');
    expect(posts[0].content, contains('第一卷整理版非常好读。'));
    expect(posts[1].floor, 2);
    expect(posts[1].content, contains('感谢分享！'));
  });

  test('Wenku8 detail strips action links from author and extracts real synopsis', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final cacheDir = await Directory.systemTemp.createTemp('lnr_detail_clean_');
    addTearDown(() async {
      await db.close();
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);
    });

    await BuiltinBookSources.seedIfEmpty(db);
    final wenku = (await db.getBookSources()).firstWhere((s) => s.id == 'wenku8_web');
    final cacheManager = CacheManager(
      db: db,
      cacheRootProvider: () async => cacheDir,
    );

    final mockClient = MockClient((request) async {
      if (request.url.path.endsWith('/book/3835.htm')) {
        const html = '''
        <html><body><div id="content">
          <table>
            <tr><td><span style="font-size:16px;"><b>绝对城学长的妖怪学讲座[推一下!] [举报/报错]</b></span></td></tr>
            <tr><td>小说作者：峰守ひろかず</td><td>文章状态：连载中</td></tr>
            <tr><td><img src="https://img.wenku8.com/image/3/3835/3835s.jpg"/></td>
              <td>
                <span class="hottext">最近章节：</span><a href="#">第十一卷 三章 彭侯</a>
                <span class="hottext">内容简介：</span><br/>
                <span style="font-size:14px;">大学生礼音与怪人学长一起解开都市妖怪谜团的故事。</span>
              </td>
            </tr>
          </table>
          <a href="https://www.wenku8.net/novel/3/3835/index.htm">小说目录</a>
        </div></body></html>''';
        return http.Response.bytes(gbk.encode(html), 200);
      }
      if (request.url.path.endsWith('/novel/3/3835/index.htm')) {
        const toc = '''
        <html><body><table class="css">
          <tr><td class="vcss" colspan="4">第一卷</td></tr>
          <tr><td class="ccss"><a href="1001.htm">序章</a></td></tr>
        </table></body></html>''';
        return http.Response.bytes(gbk.encode(toc), 200);
      }
      return http.Response('Not Found', 404);
    });

    final engine = BookSourceEngine(
      db: db,
      cacheManager: cacheManager,
      client: mockClient,
    );

    final detail = await engine.fetchDetailAndToc(
      wenku,
      const RemoteBookSummary(
        sourceId: 'wenku8_web',
        title: '绝对城学长的妖怪学讲座',
        author: '',
        bookUrl: 'https://www.wenku8.net/book/3835.htm',
      ),
    );

    expect(detail.book.author, '峰守ひろかず');
    expect(detail.book.author, isNot(contains('推一下')));
    expect(detail.book.intro, contains('解开都市妖怪谜团'));
    expect(detail.book.coverUrl, 'https://img.wenku8.com/image/3/3835/3835s.jpg');
    expect(detail.chapters.length, 1);
  });
}
