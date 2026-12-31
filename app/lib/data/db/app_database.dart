import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models.dart';

class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static const int schemaVersion = 3;

  static Future<AppDatabase> openDefault() async {
    final supportDir = await getApplicationSupportDirectory();
    final dbPath = p.join(supportDir.path, 'light_novel_reader.db');
    return openAt(dbPath);
  }

  static Future<AppDatabase> openAt(
    String dbPath, {
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _createSchema,
        onUpgrade: _upgradeSchema,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE books (
        id TEXT PRIMARY KEY,
        source_id TEXT NOT NULL,
        title TEXT NOT NULL,
        author TEXT NOT NULL DEFAULT '',
        cover_url TEXT NOT NULL DEFAULT '',
        intro TEXT NOT NULL DEFAULT '',
        local_path TEXT NOT NULL DEFAULT '',
        in_shelf INTEGER NOT NULL DEFAULT 1,
        updated_at INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE chapters (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        volume_name TEXT NOT NULL DEFAULT '正文',
        chapter_index INTEGER NOT NULL,
        title TEXT NOT NULL,
        url TEXT NOT NULL DEFAULT '',
        cached_path TEXT NOT NULL DEFAULT '',
        cached_bytes INTEGER NOT NULL DEFAULT 0,
        last_read_at INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (book_id) REFERENCES books (id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_chapters_book_order ON chapters (book_id, chapter_index)',
    );

    await db.execute('''
      CREATE TABLE reading_progress (
        book_id TEXT PRIMARY KEY,
        chapter_index INTEGER NOT NULL,
        char_offset INTEGER NOT NULL DEFAULT 0,
        chapter_title TEXT NOT NULL DEFAULT '',
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (book_id) REFERENCES books (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE bookmarks (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        chapter_index INTEGER NOT NULL,
        char_offset INTEGER NOT NULL DEFAULT 0,
        excerpt TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        updated_at INTEGER NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (book_id) REFERENCES books (id) ON DELETE CASCADE
      )
    ''');
    await db.execute('CREATE INDEX idx_bookmarks_book ON bookmarks (book_id)');

    await db.execute('''
      CREATE TABLE book_sources (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        rule_json TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1,
        updated_at INTEGER NOT NULL
      )
    ''');

    await _createSettingsTable(db);
  }

  static Future<void> _upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _createSettingsTable(db);
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE books ADD COLUMN deleted INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  static Future<void> _createSettingsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  Future<void> close() => _db.close();

  Future<String?> getSetting(String key) async {
    final rows = await _db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    await _db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// True SQLite UPSERT (`ON CONFLICT DO UPDATE`) so updating book metadata
  /// NEVER triggers `ON DELETE CASCADE` on `chapters`, `reading_progress`, or `bookmarks`.
  Future<void> upsertBook(Book book) async {
    await _db.rawInsert(
      '''
      INSERT INTO books (
        id, source_id, title, author, cover_url, intro, local_path, in_shelf, updated_at, deleted
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        source_id = excluded.source_id,
        title = excluded.title,
        author = excluded.author,
        cover_url = excluded.cover_url,
        intro = excluded.intro,
        local_path = excluded.local_path,
        in_shelf = excluded.in_shelf,
        updated_at = excluded.updated_at,
        deleted = excluded.deleted
      ''',
      [
        book.id,
        book.sourceId,
        book.title,
        book.author,
        book.coverUrl,
        book.intro,
        book.localPath,
        book.inShelf ? 1 : 0,
        book.updatedAt,
        book.deleted ? 1 : 0,
      ],
    );
  }

  Future<Book?> getBook(String bookId) async {
    final rows = await _db.query(
      'books',
      where: 'id = ?',
      whereArgs: [bookId],
      limit: 1,
    );
    return rows.isEmpty ? null : Book.fromMap(rows.first);
  }

  Future<List<Book>> getShelfBooks() async {
    final rows = await _db.query(
      'books',
      where: 'in_shelf = 1 AND deleted = 0',
      orderBy: 'updated_at DESC',
    );
    return rows.map(Book.fromMap).toList();
  }

  Future<List<Book>> getAllBooks() async {
    final rows = await _db.query('books', orderBy: 'updated_at DESC');
    return rows.map(Book.fromMap).toList();
  }

  Future<List<ReadingProgress>> getAllProgress() async {
    final rows = await _db.query('reading_progress');
    return rows.map(ReadingProgress.fromMap).toList();
  }

  Future<List<Bookmark>> getAllBookmarks() async {
    final rows = await _db.query('bookmarks');
    return rows.map(Bookmark.fromMap).toList();
  }

  Future<List<ShelfBookItem>> getShelfItems() async {
    final books = await getShelfBooks();
    if (books.isEmpty) return const [];

    final progressRows = await _db.query('reading_progress');
    final progressMap = <String, ReadingProgress>{
      for (final row in progressRows)
        row['book_id']! as String: ReadingProgress.fromMap(row),
    };

    final countRows = await _db.rawQuery(
      'SELECT book_id, COUNT(*) AS cnt FROM chapters GROUP BY book_id',
    );
    final countMap = <String, int>{
      for (final row in countRows)
        row['book_id']! as String: (row['cnt'] as int?) ?? 0,
    };

    final items = [
      for (final book in books)
        ShelfBookItem(
          book: book,
          progress: progressMap[book.id],
          chapterCount: countMap[book.id] ?? 0,
        ),
    ];
    items.sort((a, b) {
      final aTime = a.progress?.updatedAt ?? a.book.updatedAt;
      final bTime = b.progress?.updatedAt ?? b.book.updatedAt;
      return bTime.compareTo(aTime);
    });
    return items;
  }

  Future<void> deleteBook(String bookId) async {
    await _db.delete('books', where: 'id = ?', whereArgs: [bookId]);
  }

  /// Soft-deletes a book with a tombstone timestamp so WebDAV sync propagates
  /// the removal instead of resurrecting it, optionally clearing cached chapters.
  Future<void> markBookDeleted(
    String bookId, {
    int? deletedAt,
    bool clearChapters = true,
  }) async {
    final now = deletedAt ?? DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.update(
        'books',
        {'in_shelf': 0, 'deleted': 1, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [bookId],
      );
      if (clearChapters) {
        await txn.delete('chapters', where: 'book_id = ?', whereArgs: [bookId]);
      }
    });
  }

  Future<void> replaceChapters(String bookId, List<Chapter> chapters) async {
    await _db.transaction((txn) async {
      await txn.delete('chapters', where: 'book_id = ?', whereArgs: [bookId]);
      final batch = txn.batch();
      for (final chapter in chapters) {
        batch.insert(
          'chapters',
          chapter.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<Chapter>> getChapters(String bookId) async {
    final rows = await _db.query(
      'chapters',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'chapter_index ASC',
    );
    return rows.map(Chapter.fromMap).toList();
  }

  Future<void> updateChapterCache({
    required String chapterId,
    required String cachedPath,
    required int cachedBytes,
    required int lastReadAt,
  }) async {
    await _db.update(
      'chapters',
      {
        'cached_path': cachedPath,
        'cached_bytes': cachedBytes,
        'last_read_at': lastReadAt,
      },
      where: 'id = ?',
      whereArgs: [chapterId],
    );
  }

  Future<void> clearOnlineChapterCacheMetadata() async {
    await _db.rawUpdate('''
      UPDATE chapters
      SET cached_path = '', cached_bytes = 0
      WHERE book_id IN (SELECT id FROM books WHERE source_id != 'local')
    ''');
  }

  Future<void> upsertProgress(ReadingProgress progress) async {
    await _db.insert(
      'reading_progress',
      progress.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<ReadingProgress?> getProgress(String bookId) async {
    final rows = await _db.query(
      'reading_progress',
      where: 'book_id = ?',
      whereArgs: [bookId],
      limit: 1,
    );
    return rows.isEmpty ? null : ReadingProgress.fromMap(rows.first);
  }

  Future<void> upsertBookmark(Bookmark bookmark) async {
    await _db.insert(
      'bookmarks',
      bookmark.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Bookmark>> getBookmarks(String bookId) async {
    final rows = await _db.query(
      'bookmarks',
      where: 'book_id = ? AND deleted = 0',
      whereArgs: [bookId],
      orderBy: 'updated_at DESC',
    );
    return rows.map(Bookmark.fromMap).toList();
  }

  Future<List<Bookmark>> getActiveBookmarks() async {
    final rows = await _db.query(
      'bookmarks',
      where: 'deleted = 0',
      orderBy: 'updated_at DESC',
    );
    return rows.map(Bookmark.fromMap).toList();
  }

  Future<void> deleteBookmark(String bookmarkId) async {
    await _db.update(
      'bookmarks',
      {
        'deleted': 1,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [bookmarkId],
    );
  }

  Future<void> upsertBookSource(BookSource source) async {
    await _db.insert(
      'book_sources',
      source.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<BookSource>> getBookSources() async {
    final rows = await _db.query(
      'book_sources',
      orderBy: "CASE WHEN id = 'wenku8_web' THEN 0 ELSE 1 END ASC, updated_at DESC",
    );
    return rows.map(BookSource.fromMap).toList();
  }

  Future<void> deleteBookSource(String sourceId) async {
    await _db.delete('book_sources', where: 'id = ?', whereArgs: [sourceId]);
  }
}
