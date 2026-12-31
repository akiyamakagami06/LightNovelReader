import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../db/app_database.dart';
import '../models.dart';
import 'sync_models.dart';

class WebDavConfig {
  const WebDavConfig({
    this.enabled = false,
    this.baseUrl = '',
    this.username = '',
    this.password = '',
    this.lastSyncAt = 0,
  });

  final bool enabled;
  final String baseUrl;
  final String username;
  final String password;
  final int lastSyncAt;

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      username.trim().isNotEmpty &&
      password.isNotEmpty;

  WebDavConfig copyWith({
    bool? enabled,
    String? baseUrl,
    String? username,
    String? password,
    int? lastSyncAt,
  }) => WebDavConfig(
    enabled: enabled ?? this.enabled,
    baseUrl: baseUrl ?? this.baseUrl,
    username: username ?? this.username,
    password: password ?? this.password,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
  );
}

abstract interface class SyncProvider {
  Future<void> testConnection();
  Future<SyncSnapshot?> downloadSnapshot();
  Future<void> uploadSnapshot(SyncSnapshot snapshot);
}

class WebDavSyncProvider implements SyncProvider {
  WebDavSyncProvider({required this.config, http.Client? client})
    : _client = client ?? http.Client();

  final WebDavConfig config;
  final http.Client _client;

  static const String syncFileName = 'sync-state.v1.json';

  Uri _fileUri() {
    final trimmed = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$trimmed/$syncFileName');
  }

  Map<String, String> _authHeaders({bool jsonContent = false}) {
    final token = base64Encode(
      utf8.encode('${config.username.trim()}:${config.password}'),
    );
    return {
      'Authorization': 'Basic $token',
      if (jsonContent) 'Content-Type': 'application/json; charset=utf-8',
    };
  }

  @override
  Future<void> testConnection() async {
    if (!config.isConfigured) {
      throw const FormatException('请先填写完整的 WebDAV 地址、账号和应用密码');
    }
    final resp = await _client
        .get(_fileUri(), headers: _authHeaders())
        .timeout(const Duration(seconds: 15));
    // 200 (file exists) or 404 (folder reachable, first sync) both prove auth works.
    if (resp.statusCode == 200 || resp.statusCode == 404) return;
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw const FormatException('WebDAV 账号或应用密码认证失败（401/403）');
    }
    throw FormatException('WebDAV 连接异常（HTTP ${resp.statusCode}）');
  }

  @override
  Future<SyncSnapshot?> downloadSnapshot() async {
    final resp = await _client
        .get(_fileUri(), headers: _authHeaders())
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode == 404) return null;
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw FormatException('拉取云端同步记录失败（HTTP ${resp.statusCode}）');
    }
    final text = utf8.decode(resp.bodyBytes, allowMalformed: true).trim();
    if (text.isEmpty) return null;
    return SyncSnapshot.decodeJson(text);
  }

  @override
  Future<void> uploadSnapshot(SyncSnapshot snapshot) async {
    final resp = await _client
        .put(
          _fileUri(),
          headers: _authHeaders(jsonContent: true),
          body: utf8.encode(snapshot.encodeJson()),
        )
        .timeout(const Duration(seconds: 20));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw FormatException('上传云端同步记录失败（HTTP ${resp.statusCode}）');
    }
  }
}

class SyncResult {
  const SyncResult({
    required this.syncedAt,
    required this.bookCount,
    required this.progressCount,
    required this.sourceCount,
  });

  final int syncedAt;
  final int bookCount;
  final int progressCount;
  final int sourceCount;
}

class SyncManager {
  SyncManager({required this.db, this.client});

  final AppDatabase db;
  final http.Client? client;

  bool _syncing = false;

  Future<String> _getOrCreateDeviceId() async {
    final existing = await db.getSetting('sync.deviceId');
    if (existing != null && existing.isNotEmpty) return existing;
    final rand = Random().nextInt(1 << 30).toRadixString(16);
    final id = 'dev_$rand';
    await db.setSetting('sync.deviceId', id);
    return id;
  }

  Future<WebDavConfig> loadConfig() async {
    return WebDavConfig(
      enabled: (await db.getSetting('sync.webdav.enabled')) == 'true',
      baseUrl: (await db.getSetting('sync.webdav.url')) ?? '',
      username: (await db.getSetting('sync.webdav.username')) ?? '',
      password: (await db.getSetting('sync.webdav.password')) ?? '',
      lastSyncAt: int.tryParse(
            (await db.getSetting('sync.webdav.lastSyncAt')) ?? '',
          ) ??
          0,
    );
  }

  Future<void> saveConfig(WebDavConfig config) async {
    await db.setSetting('sync.webdav.enabled', config.enabled ? 'true' : 'false');
    await db.setSetting('sync.webdav.url', config.baseUrl.trim());
    await db.setSetting('sync.webdav.username', config.username.trim());
    await db.setSetting('sync.webdav.password', config.password);
    if (config.lastSyncAt > 0) {
      await db.setSetting('sync.webdav.lastSyncAt', '${config.lastSyncAt}');
    }
  }

  Future<void> testConfig(WebDavConfig config) async {
    final provider = WebDavSyncProvider(config: config, client: client);
    await provider.testConnection();
  }

  Future<SyncResult> syncNow({WebDavConfig? overrideConfig}) async {
    if (_syncing) {
      throw const FormatException('正在同步中，请稍候');
    }
    _syncing = true;
    try {
      final config = overrideConfig ?? await loadConfig();
      if (!config.isConfigured) {
        throw const FormatException('请先配置 WebDAV 地址、账号与应用密码');
      }
      final provider = WebDavSyncProvider(config: config, client: client);
      final deviceId = await _getOrCreateDeviceId();

      final localBooks = (await db.getAllBooks())
          .where((b) => !b.isLocal)
          .toList();
      final localProgressList = (await db.getAllProgress())
          .where((p) => !p.bookId.startsWith('local:'))
          .toList();
      final localBookmarks = (await db.getAllBookmarks())
          .where((bm) => !bm.bookId.startsWith('local:'))
          .toList();
      final localSources = await db.getBookSources();

      final now = DateTime.now().millisecondsSinceEpoch;
      final localSnapshot = SyncSnapshot(
        deviceId: deviceId,
        updatedAt: now,
        books: localBooks,
        progress: {for (final p in localProgressList) p.bookId: p},
        bookmarks: localBookmarks,
        sources: localSources,
      );

      final remoteSnapshot = await provider.downloadSnapshot();
      final merged = remoteSnapshot == null
          ? localSnapshot
          : mergeSyncSnapshots(
              localSnapshot,
              remoteSnapshot,
              deviceId: deviceId,
              nowMs: now,
              lastSyncAt: config.lastSyncAt,
            );

      // Apply merged data back into local SQLite.
      // Note: `upsertBook` uses ON CONFLICT DO UPDATE so chapters/progress are preserved.
      for (final book in merged.books) {
        if (book.isLocal) continue;
        await db.upsertBook(book);
        if (book.deleted) {
          await db.markBookDeleted(book.id, deletedAt: book.updatedAt);
        }
      }
      for (final progress in merged.progress.values) {
        if (merged.books.any((b) => b.id == progress.bookId)) {
          await db.upsertProgress(progress);
        }
      }
      for (final bookmark in merged.bookmarks) {
        if (merged.books.any((b) => b.id == bookmark.bookId)) {
          await db.upsertBookmark(bookmark);
        }
      }
      for (final source in merged.sources) {
        await db.upsertBookSource(source);
      }

      await provider.uploadSnapshot(merged);
      await db.setSetting('sync.webdav.lastSyncAt', '$now');

      return SyncResult(
        syncedAt: now,
        bookCount: merged.books.where((b) => !b.deleted).length,
        progressCount: merged.progress.length,
        sourceCount: merged.sources.length,
      );
    } finally {
      _syncing = false;
    }
  }

  /// Checks whether another device has uploaded a different, newer/further
  /// reading progress for [bookId] on WebDAV so the reader can offer a jump prompt.
  Future<ReadingProgress?> checkRemoteNewerProgress(
    String bookId, {
    required int localChapterIndex,
    required int localCharOffset,
    WebDavConfig? overrideConfig,
  }) async {
    if (bookId.startsWith('local:')) return null;
    final config = overrideConfig ?? await loadConfig();
    if (!config.enabled || !config.isConfigured) return null;
    try {
      final deviceId = await _getOrCreateDeviceId();
      final provider = WebDavSyncProvider(config: config, client: client);
      final remote = await provider.downloadSnapshot();
      if (remote == null || remote.deviceId == deviceId) return null;
      final candidate = remote.progress[bookId];
      if (candidate == null) return null;
      final sameSpot =
          candidate.chapterIndex == localChapterIndex &&
          (candidate.charOffset - localCharOffset).abs() < 30;
      if (sameSpot) return null;

      final isFurther =
          candidate.chapterIndex > localChapterIndex ||
          (candidate.chapterIndex == localChapterIndex &&
              candidate.charOffset > localCharOffset + 30);
      final isNewerThanLastSync = candidate.updatedAt > config.lastSyncAt;
      if (isFurther || isNewerThanLastSync) {
        return candidate;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Safe background trigger for chapter switches and app foreground resumes.
  Future<bool> syncSilentlyIfEnabled() async {
    if (_syncing) return false;
    final config = await loadConfig();
    if (!config.enabled || !config.isConfigured) return false;
    try {
      await syncNow(overrideConfig: config);
      return true;
    } catch (_) {
      return false;
    }
  }
}
