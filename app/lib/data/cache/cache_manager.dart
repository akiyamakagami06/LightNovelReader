import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../db/app_database.dart';

/// Manages all re-downloadable online cache (chapters, illustrations, covers)
/// strictly inside the OS Caches directory with an automatic LRU size cap.
class CacheManager {
  CacheManager({
    required this.db,
    Future<Directory> Function()? cacheRootProvider,
  }) : _cacheRootProvider = cacheRootProvider ?? _defaultCacheRoot;

  final AppDatabase db;
  final Future<Directory> Function() _cacheRootProvider;

  static const String _limitSettingKey = 'cache.maxBytes';
  static const int defaultMaxBytes = 200 * 1024 * 1024; // 200 MB
  static const List<int> presetLimitsMb = [100, 200, 500];

  static Future<Directory> _defaultCacheRoot() async {
    // On iOS this maps to Library/Caches (evictable by OS, excluded from iCloud backup).
    final cacheBase = await getApplicationCacheDirectory();
    final dir = Directory(p.join(cacheBase.path, 'online_cache'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<int> getMaxBytes() async {
    final raw = await db.getSetting(_limitSettingKey);
    final parsed = raw != null ? int.tryParse(raw) : null;
    if (parsed == null || parsed <= 0) return defaultMaxBytes;
    return parsed;
  }

  Future<void> setMaxBytes(int bytes) async {
    if (bytes <= 0) throw ArgumentError.value(bytes, 'bytes', 'must be > 0');
    await db.setSetting(_limitSettingKey, '$bytes');
    await enforceLimit();
  }

  Future<File> _fileForKey(String cacheKey, {String extension = '.bin'}) async {
    final root = await _cacheRootProvider();
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    final hash = sha256.convert(utf8.encode(cacheKey)).toString();
    return File(p.join(root.path, '$hash$extension'));
  }

  /// Writes bytes to Caches and immediately evicts least-recently-used files if over limit.
  Future<File> putBytes(
    String cacheKey,
    Uint8List bytes, {
    String extension = '.bin',
    DateTime? timestamp,
  }) async {
    final file = await _fileForKey(cacheKey, extension: extension);
    await file.writeAsBytes(bytes, flush: true);
    if (timestamp != null) {
      await file.setLastModified(timestamp);
    }
    await enforceLimit(protectedPath: file.path);
    return file;
  }

  /// Reads cached bytes and refreshes last-modified time so active reads stay hot in LRU.
  Future<Uint8List?> getBytes(
    String cacheKey, {
    String extension = '.bin',
    DateTime? touchTime,
  }) async {
    final file = await _fileForKey(cacheKey, extension: extension);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    try {
      await file.setLastModified(touchTime ?? DateTime.now());
    } catch (_) {
      // Ignore mtime errors on read-only edge cases.
    }
    return bytes;
  }

  Future<int> totalCachedBytes() async {
    final entries = await _listEntries();
    return entries.fold<int>(0, (sum, item) => sum + item.bytes);
  }

  Future<int> cachedFileCount() async {
    final entries = await _listEntries();
    return entries.length;
  }

  /// Evicts oldest files until total cache size is <= maxBytes.
  Future<int> enforceLimit({String? protectedPath}) async {
    final maxBytes = await getMaxBytes();
    final entries = await _listEntries();
    var total = entries.fold<int>(0, (sum, item) => sum + item.bytes);
    if (total <= maxBytes) return 0;

    // Sort oldest last-modified first (LRU).
    entries.sort((a, b) => a.modified.compareTo(b.modified));

    var evictedCount = 0;
    for (final entry in entries) {
      if (total <= maxBytes) break;
      if (protectedPath != null && entry.file.path == protectedPath) continue;
      try {
        await entry.file.delete();
        total -= entry.bytes;
        evictedCount++;
      } catch (_) {
        // Skip locked/missing files gracefully.
      }
    }
    return evictedCount;
  }

  Future<void> clearAll() async {
    final root = await _cacheRootProvider();
    if (await root.exists()) {
      await for (final entity in root.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
    await db.clearOnlineChapterCacheMetadata();
  }

  Future<List<({File file, int bytes, DateTime modified})>> _listEntries() async {
    final root = await _cacheRootProvider();
    if (!await root.exists()) return const [];
    final result = <({File file, int bytes, DateTime modified})>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      try {
        final stat = await entity.stat();
        result.add((file: entity, bytes: stat.size, modified: stat.modified));
      } catch (_) {}
    }
    return result;
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
