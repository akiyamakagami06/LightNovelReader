import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../db/app_database.dart';
import '../models.dart';
import 'epub_parser.dart';
import 'txt_parser.dart';

class LocalBookImporter {
  LocalBookImporter({
    required this.db,
    Future<Directory> Function()? storageRootProvider,
  }) : _storageRootProvider =
           storageRootProvider ?? _defaultLocalBooksDir;

  final AppDatabase db;
  final Future<Directory> Function() _storageRootProvider;

  static Future<Directory> _defaultLocalBooksDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'local_books'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Book> importBytes({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final ext = p.extension(fileName).toLowerCase();
    final ParsedLocalBook parsed;
    if (ext == '.txt') {
      parsed = TxtParser.parse(fileName: fileName, bytes: bytes);
    } else if (ext == '.epub') {
      parsed = EpubParser.parse(fileName: fileName, bytes: bytes);
    } else {
      throw FormatException('暂不支持该格式：$ext（第一版支持 TXT 与 EPUB）');
    }

    if (parsed.chapters.isEmpty) {
      throw const FormatException('未能从文件中解析出有效正文内容');
    }

    final hash = sha256.convert(bytes).toString().substring(0, 16);
    final bookId = 'local:$hash';
    final now = DateTime.now().millisecondsSinceEpoch;

    final rootDir = await _storageRootProvider();
    final bookDir = Directory(p.join(rootDir.path, hash));
    final chaptersDir = Directory(p.join(bookDir.path, 'chapters'));
    await chaptersDir.create(recursive: true);

    var coverPath = '';
    if (parsed.coverBytes != null && parsed.coverBytes!.isNotEmpty) {
      final coverFile = File(p.join(bookDir.path, 'cover${parsed.coverExtension}'));
      await coverFile.writeAsBytes(parsed.coverBytes!, flush: true);
      coverPath = coverFile.path;
    }

    if (parsed.illustrations.isNotEmpty) {
      final imgDir = Directory(p.join(bookDir.path, 'images'));
      await imgDir.create(recursive: true);
      for (final entry in parsed.illustrations.entries) {
        final safeKey = sha256.convert(utf8.encode(entry.key)).toString().substring(0, 16);
        final imgExt = p.posix.extension(entry.key).toLowerCase();
        final imgFile = File(
          p.join(imgDir.path, '$safeKey${imgExt.isEmpty ? '.img' : imgExt}'),
        );
        await imgFile.writeAsBytes(entry.value, flush: true);
      }
    }

    final book = Book(
      id: bookId,
      sourceId: 'local',
      title: parsed.title,
      author: parsed.author,
      coverUrl: coverPath,
      intro: parsed.intro,
      localPath: bookDir.path,
      inShelf: true,
      updatedAt: now,
    );

    final chapters = <Chapter>[];
    for (var i = 0; i < parsed.chapters.length; i++) {
      final item = parsed.chapters[i];
      final chapterFile = File(p.join(chaptersDir.path, 'c$i.txt'));
      final encoded = utf8.encode(item.content);
      await chapterFile.writeAsBytes(encoded, flush: true);
      chapters.add(
        Chapter(
          id: '$bookId:$i',
          bookId: bookId,
          volumeName: item.volumeName,
          chapterIndex: i,
          title: item.title,
          cachedPath: chapterFile.path,
          cachedBytes: encoded.length,
        ),
      );
    }

    await db.upsertBook(book);
    await db.replaceChapters(bookId, chapters);
    return book;
  }

  Future<void> removeBookAndFiles(
    Book book, {
    bool keepProgress = false,
    bool clearCacheFiles = true,
  }) async {
    if (book.isLocal) {
      if (keepProgress) {
        await db.markBookDeleted(book.id, clearChapters: true);
      } else {
        await db.deleteBook(book.id);
      }
      if (book.localPath.isNotEmpty) {
        final dir = Directory(book.localPath);
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    } else {
      if (clearCacheFiles) {
        final chapters = await db.getChapters(book.id);
        for (final ch in chapters) {
          if (ch.cachedPath.isEmpty) continue;
          try {
            final file = File(ch.cachedPath);
            if (await file.exists()) {
              await file.delete();
            }
          } catch (_) {}
        }
      }
      await db.markBookDeleted(book.id, clearChapters: clearCacheFiles);
    }
  }
}
