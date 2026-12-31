import 'dart:convert';

import '../models.dart';

class SyncSnapshot {
  const SyncSnapshot({
    this.schemaVersion = 1,
    required this.deviceId,
    required this.updatedAt,
    required this.books,
    required this.progress,
    required this.bookmarks,
    required this.sources,
  });

  final int schemaVersion;
  final String deviceId;
  final int updatedAt;
  final List<Book> books;
  final Map<String, ReadingProgress> progress;
  final List<Bookmark> bookmarks;
  final List<BookSource> sources;

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'deviceId': deviceId,
    'updatedAt': updatedAt,
    'books': [for (final b in books) b.toMap()],
    'progress': {
      for (final entry in progress.entries) entry.key: entry.value.toMap(),
    },
    'bookmarks': [for (final bm in bookmarks) bm.toMap()],
    'sources': [for (final s in sources) s.toMap()],
  };

  String encodeJson() => jsonEncode(toJson());

  factory SyncSnapshot.decodeJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('云端同步文件格式无效');
    }
    final version = decoded['schemaVersion'] as int? ?? 1;
    if (version != 1) {
      throw FormatException('不支持的同步文件版本：$version');
    }

    final books = <Book>[
      if (decoded['books'] is List)
        for (final item in decoded['books'] as List)
          if (item is Map<String, dynamic>) Book.fromMap(item),
    ];

    final progress = <String, ReadingProgress>{};
    if (decoded['progress'] is Map) {
      for (final entry in (decoded['progress'] as Map).entries) {
        if (entry.value is Map<String, dynamic>) {
          progress['${entry.key}'] = ReadingProgress.fromMap(
            entry.value as Map<String, dynamic>,
          );
        }
      }
    }

    final bookmarks = <Bookmark>[
      if (decoded['bookmarks'] is List)
        for (final item in decoded['bookmarks'] as List)
          if (item is Map<String, dynamic>) Bookmark.fromMap(item),
    ];

    final sources = <BookSource>[
      if (decoded['sources'] is List)
        for (final item in decoded['sources'] as List)
          if (item is Map<String, dynamic>) BookSource.fromMap(item),
    ];

    return SyncSnapshot(
      schemaVersion: version,
      deviceId: (decoded['deviceId'] as String?) ?? 'unknown',
      updatedAt: (decoded['updatedAt'] as int?) ?? 0,
      books: books,
      progress: progress,
      bookmarks: bookmarks,
      sources: sources,
    );
  }
}

bool _isProgressFurther(ReadingProgress a, ReadingProgress b) {
  if (a.chapterIndex != b.chapterIndex) {
    return a.chapterIndex > b.chapterIndex;
  }
  return a.charOffset > b.charOffset;
}

/// Deterministic, idempotent merge:
/// - Books / bookmarks / sources: newest `updatedAt` wins.
/// - Reading progress:
///   - When there is NO offline conflict (at most one side changed after `lastSyncAt`),
///     newest `updatedAt` wins so users can freely re-read earlier chapters.
///   - When BOTH devices modified the same book offline (`l.updatedAt > lastSyncAt`
///     and `r.updatedAt > lastSyncAt`), further reading progress wins so offline
///     progress is never rolled back.
/// Local books (`sourceId == 'local'` / `local:` IDs) are kept device-only and stripped
/// from cloud snapshots so they never resurrect as empty shells after deletion.
SyncSnapshot mergeSyncSnapshots(
  SyncSnapshot local,
  SyncSnapshot remote, {
  required String deviceId,
  int? nowMs,
  int lastSyncAt = 0,
}) {
  final bookMap = <String, Book>{
    for (final b in local.books)
      if (!b.isLocal) b.id: b,
  };
  for (final r in remote.books) {
    if (r.isLocal) continue;
    final l = bookMap[r.id];
    if (l == null || r.updatedAt > l.updatedAt) {
      bookMap[r.id] = r;
    }
  }

  final progressMap = <String, ReadingProgress>{
    for (final entry in local.progress.entries)
      if (!entry.key.startsWith('local:')) entry.key: entry.value,
  };
  for (final entry in remote.progress.entries) {
    if (entry.key.startsWith('local:')) continue;
    final l = progressMap[entry.key];
    final r = entry.value;
    if (l == null) {
      progressMap[entry.key] = r;
      continue;
    }

    final bothModifiedOffline =
        lastSyncAt > 0 &&
        l.updatedAt > lastSyncAt &&
        r.updatedAt > lastSyncAt &&
        (l.chapterIndex != r.chapterIndex || l.charOffset != r.charOffset);

    if (bothModifiedOffline) {
      final winner = _isProgressFurther(r, l) ? r : l;
      final mergedTime = l.updatedAt > r.updatedAt ? l.updatedAt : r.updatedAt;
      progressMap[entry.key] = ReadingProgress(
        bookId: winner.bookId,
        chapterIndex: winner.chapterIndex,
        charOffset: winner.charOffset,
        chapterTitle: winner.chapterTitle,
        updatedAt: mergedTime,
      );
    } else if (r.updatedAt > l.updatedAt) {
      progressMap[entry.key] = r;
    }
  }

  final bookmarkMap = <String, Bookmark>{
    for (final bm in local.bookmarks)
      if (!bm.bookId.startsWith('local:')) bm.id: bm,
  };
  for (final r in remote.bookmarks) {
    if (r.bookId.startsWith('local:')) continue;
    final l = bookmarkMap[r.id];
    if (l == null || r.updatedAt > l.updatedAt) {
      bookmarkMap[r.id] = r;
    }
  }

  final sourceMap = <String, BookSource>{
    for (final s in local.sources) s.id: s,
  };
  for (final r in remote.sources) {
    final l = sourceMap[r.id];
    if (l == null || r.updatedAt > l.updatedAt) {
      sourceMap[r.id] = r;
    }
  }

  return SyncSnapshot(
    schemaVersion: 1,
    deviceId: deviceId,
    updatedAt: nowMs ?? DateTime.now().millisecondsSinceEpoch,
    books: bookMap.values.toList(),
    progress: progressMap,
    bookmarks: bookmarkMap.values.toList(),
    sources: sourceMap.values.toList(),
  );
}
