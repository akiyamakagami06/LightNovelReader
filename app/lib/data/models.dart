import 'dart:convert';

class Book {
  const Book({
    required this.id,
    required this.sourceId,
    required this.title,
    this.author = '',
    this.coverUrl = '',
    this.intro = '',
    this.localPath = '',
    this.inShelf = true,
    required this.updatedAt,
    this.deleted = false,
  });

  final String id;
  final String sourceId;
  final String title;
  final String author;
  final String coverUrl;
  final String intro;
  final String localPath;
  final bool inShelf;
  final int updatedAt;
  final bool deleted;

  bool get isLocal => sourceId == 'local';

  Book copyWith({
    String? title,
    String? author,
    String? coverUrl,
    String? intro,
    String? localPath,
    bool? inShelf,
    int? updatedAt,
    bool? deleted,
  }) => Book(
    id: id,
    sourceId: sourceId,
    title: title ?? this.title,
    author: author ?? this.author,
    coverUrl: coverUrl ?? this.coverUrl,
    intro: intro ?? this.intro,
    localPath: localPath ?? this.localPath,
    inShelf: inShelf ?? this.inShelf,
    updatedAt: updatedAt ?? this.updatedAt,
    deleted: deleted ?? this.deleted,
  );

  Map<String, Object?> toMap() => {
    'id': id,
    'source_id': sourceId,
    'title': title,
    'author': author,
    'cover_url': coverUrl,
    'intro': intro,
    'local_path': localPath,
    'in_shelf': inShelf ? 1 : 0,
    'updated_at': updatedAt,
    'deleted': deleted ? 1 : 0,
  };

  factory Book.fromMap(Map<String, Object?> map) => Book(
    id: map['id']! as String,
    sourceId: map['source_id']! as String,
    title: map['title']! as String,
    author: (map['author'] as String?) ?? '',
    coverUrl: (map['cover_url'] as String?) ?? '',
    intro: (map['intro'] as String?) ?? '',
    localPath: (map['local_path'] as String?) ?? '',
    inShelf: (map['in_shelf'] as int? ?? 0) == 1,
    updatedAt: map['updated_at']! as int,
    deleted: (map['deleted'] as int? ?? 0) == 1,
  );
}

class Chapter {
  const Chapter({
    required this.id,
    required this.bookId,
    this.volumeName = '正文',
    required this.chapterIndex,
    required this.title,
    this.url = '',
    this.cachedPath = '',
    this.cachedBytes = 0,
    this.lastReadAt = 0,
  });

  final String id;
  final String bookId;
  final String volumeName;
  final int chapterIndex;
  final String title;
  final String url;
  final String cachedPath;
  final int cachedBytes;
  final int lastReadAt;

  bool get isCached => cachedPath.isNotEmpty && cachedBytes > 0;

  Map<String, Object?> toMap() => {
    'id': id,
    'book_id': bookId,
    'volume_name': volumeName,
    'chapter_index': chapterIndex,
    'title': title,
    'url': url,
    'cached_path': cachedPath,
    'cached_bytes': cachedBytes,
    'last_read_at': lastReadAt,
  };

  factory Chapter.fromMap(Map<String, Object?> map) => Chapter(
    id: map['id']! as String,
    bookId: map['book_id']! as String,
    volumeName: (map['volume_name'] as String?) ?? '正文',
    chapterIndex: map['chapter_index']! as int,
    title: map['title']! as String,
    url: (map['url'] as String?) ?? '',
    cachedPath: (map['cached_path'] as String?) ?? '',
    cachedBytes: (map['cached_bytes'] as int?) ?? 0,
    lastReadAt: (map['last_read_at'] as int?) ?? 0,
  );
}

class ReadingProgress {
  const ReadingProgress({
    required this.bookId,
    required this.chapterIndex,
    this.charOffset = 0,
    this.chapterTitle = '',
    required this.updatedAt,
  });

  final String bookId;
  final int chapterIndex;
  final int charOffset;
  final String chapterTitle;
  final int updatedAt;

  Map<String, Object?> toMap() => {
    'book_id': bookId,
    'chapter_index': chapterIndex,
    'char_offset': charOffset,
    'chapter_title': chapterTitle,
    'updated_at': updatedAt,
  };

  factory ReadingProgress.fromMap(Map<String, Object?> map) => ReadingProgress(
    bookId: map['book_id']! as String,
    chapterIndex: map['chapter_index']! as int,
    charOffset: (map['char_offset'] as int?) ?? 0,
    chapterTitle: (map['chapter_title'] as String?) ?? '',
    updatedAt: map['updated_at']! as int,
  );
}

class Bookmark {
  const Bookmark({
    required this.id,
    required this.bookId,
    required this.chapterIndex,
    this.charOffset = 0,
    this.excerpt = '',
    this.note = '',
    required this.updatedAt,
    this.deleted = false,
  });

  final String id;
  final String bookId;
  final int chapterIndex;
  final int charOffset;
  final String excerpt;
  final String note;
  final int updatedAt;
  final bool deleted;

  Map<String, Object?> toMap() => {
    'id': id,
    'book_id': bookId,
    'chapter_index': chapterIndex,
    'char_offset': charOffset,
    'excerpt': excerpt,
    'note': note,
    'updated_at': updatedAt,
    'deleted': deleted ? 1 : 0,
  };

  factory Bookmark.fromMap(Map<String, Object?> map) => Bookmark(
    id: map['id']! as String,
    bookId: map['book_id']! as String,
    chapterIndex: map['chapter_index']! as int,
    charOffset: (map['char_offset'] as int?) ?? 0,
    excerpt: (map['excerpt'] as String?) ?? '',
    note: (map['note'] as String?) ?? '',
    updatedAt: map['updated_at']! as int,
    deleted: (map['deleted'] as int? ?? 0) == 1,
  );
}

class BookSource {
  const BookSource({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.ruleJson,
    this.enabled = true,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String ruleJson;
  final bool enabled;
  final int updatedAt;

  Map<String, Object?> decodedRule() {
    final decoded = jsonDecode(ruleJson);
    return decoded is Map<String, Object?> ? decoded : const {};
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'base_url': baseUrl,
    'rule_json': ruleJson,
    'enabled': enabled ? 1 : 0,
    'updated_at': updatedAt,
  };

  factory BookSource.fromMap(Map<String, Object?> map) => BookSource(
    id: map['id']! as String,
    name: map['name']! as String,
    baseUrl: map['base_url']! as String,
    ruleJson: map['rule_json']! as String,
    enabled: (map['enabled'] as int? ?? 1) == 1,
    updatedAt: map['updated_at']! as int,
  );
}

class ShelfBookItem {
  const ShelfBookItem({
    required this.book,
    this.progress,
    this.chapterCount = 0,
  });

  final Book book;
  final ReadingProgress? progress;
  final int chapterCount;
}
