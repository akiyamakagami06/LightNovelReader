import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:light_novel_reader/data/db/app_database.dart';
import 'package:light_novel_reader/data/local/epub_parser.dart';
import 'package:light_novel_reader/data/local/local_book_importer.dart';
import 'package:light_novel_reader/data/local/txt_parser.dart';
import 'package:light_novel_reader/data/models.dart';

Uint8List _buildMinimalEpub() {
  final archive = Archive();

  void addText(String name, String text) {
    final data = utf8.encode(text);
    archive.addFile(ArchiveFile(name, data.length, data));
  }

  addText('mimetype', 'application/epub+zip');
  addText(
    'META-INF/container.xml',
    '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''',
  );
  addText(
    'OEBPS/content.opf',
    '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>异世界测试轻小说</dc:title>
    <dc:creator>测试作者</dc:creator>
    <meta name="cover" content="cover-img"/>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="ch1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="cover-img" href="Images/cover.jpg" media-type="image/jpeg"/>
    <item id="illus1" href="Images/p1.png" media-type="image/png"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="ch1"/>
  </spine>
</package>''',
  );
  addText(
    'OEBPS/toc.ncx',
    '''<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <navMap>
    <navPoint id="np1" playOrder="1">
      <navLabel><text>第一章 启程</text></navLabel>
      <content src="Text/ch1.xhtml"/>
    </navPoint>
  </navMap>
</ncx>''',
  );
  addText(
    'OEBPS/Text/ch1.xhtml',
    '''<html xmlns="http://www.w3.org/1999/xhtml">
<body>
  <h1>第一章 启程</h1>
  <p>晨光洒在石板路上。</p>
  <div><img src="../Images/p1.png"/></div>
  <p>冒险就此开始。</p>
</body>
</html>''',
  );
  final fakeJpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
  archive.addFile(ArchiveFile('OEBPS/Images/cover.jpg', fakeJpg.length, fakeJpg));
  final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
  archive.addFile(ArchiveFile('OEBPS/Images/p1.png', fakePng.length, fakePng));

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  sqfliteFfiInit();

  test('SQLite 5 tables CRUD and cascade delete work', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    addTearDown(db.close);

    final now = DateTime.now().millisecondsSinceEpoch;
    await db.upsertBook(
      Book(
        id: 'wenku8:1001',
        sourceId: 'wenku8',
        title: '测试轻小说',
        author: '作者A',
        updatedAt: now,
      ),
    );
    await db.replaceChapters('wenku8:1001', [
      const Chapter(
        id: 'wenku8:1001:0',
        bookId: 'wenku8:1001',
        volumeName: '第一卷',
        chapterIndex: 0,
        title: '序章',
      ),
    ]);
    await db.upsertProgress(
      ReadingProgress(
        bookId: 'wenku8:1001',
        chapterIndex: 0,
        charOffset: 120,
        chapterTitle: '序章',
        updatedAt: now + 10,
      ),
    );
    await db.upsertBookmark(
      Bookmark(
        id: 'bm1',
        bookId: 'wenku8:1001',
        chapterIndex: 0,
        charOffset: 120,
        excerpt: '喜欢的一句话',
        updatedAt: now + 20,
      ),
    );
    await db.upsertBookSource(
      BookSource(
        id: 'src1',
        name: '自定义书源',
        baseUrl: 'https://example.com',
        ruleJson: '{"search":"/s"}',
        updatedAt: now,
      ),
    );

    final shelf = await db.getShelfItems();
    expect(shelf.length, 1);
    expect(shelf.first.chapterCount, 1);
    expect(shelf.first.progress?.charOffset, 120);
    expect((await db.getBookmarks('wenku8:1001')).length, 1);
    expect((await db.getBookSources()).length, 1);

    await db.deleteBook('wenku8:1001');
    expect(await db.getChapters('wenku8:1001'), isEmpty);
    expect(await db.getProgress('wenku8:1001'), isNull);
    expect(await db.getBookmarks('wenku8:1001'), isEmpty);
  });

  test('TxtParser splits volumes and chapters accurately', () {
    const sample = '''
第一卷 相遇
序章
这是序章正文。

第一章 初次见面
第一段内容。
第二段内容。
''';
    final parsed = TxtParser.parse(
      fileName: '我的轻小说.txt',
      bytes: Uint8List.fromList(utf8.encode(sample)),
    );
    expect(parsed.title, '我的轻小说');
    expect(parsed.chapters.length, 2);
    expect(parsed.chapters[0].volumeName, '第一卷 相遇');
    expect(parsed.chapters[0].title, '序章');
    expect(parsed.chapters[1].title, '第一章 初次见面');
  });

  test('EpubParser extracts metadata, cover, text and illustrations', () {
    final parsed = EpubParser.parse(
      fileName: 'demo.epub',
      bytes: _buildMinimalEpub(),
    );
    expect(parsed.title, '异世界测试轻小说');
    expect(parsed.author, '测试作者');
    expect(parsed.coverBytes, isNotNull);
    expect(parsed.chapters.length, 1);
    expect(parsed.chapters.first.title, '第一章 启程');
    expect(parsed.chapters.first.content, contains('[IMG:OEBPS/Images/p1.png]'));
    expect(parsed.illustrations.containsKey('OEBPS/Images/p1.png'), isTrue);
  });

  test('LocalBookImporter imports TXT and EPUB into SQLite and disk', () async {
    final db = await AppDatabase.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final tempDir = await Directory.systemTemp.createTemp('lnr_test_');
    addTearDown(() async {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final importer = LocalBookImporter(
      db: db,
      storageRootProvider: () async => tempDir,
    );

    final txtBook = await importer.importBytes(
      fileName: '测试文本.txt',
      bytes: Uint8List.fromList(utf8.encode('第一章 开始\n你好世界')),
    );
    final epubBook = await importer.importBytes(
      fileName: '测试电子书.epub',
      bytes: _buildMinimalEpub(),
    );

    final shelf = await db.getShelfItems();
    expect(shelf.length, 2);

    final epubChapters = await db.getChapters(epubBook.id);
    expect(epubChapters.length, 1);
    expect(await File(epubChapters.first.cachedPath).exists(), isTrue);

    await importer.removeBookAndFiles(txtBook);
    expect((await db.getShelfItems()).length, 1);
    expect(await Directory(txtBook.localPath).exists(), isFalse);
  });
}
