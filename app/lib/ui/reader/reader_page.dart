import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/stats/reading_stats_tracker.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../bookshelf/volume_cache_sheet.dart';
import '../settings/font_settings_page.dart';
import '../settings/haptics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/sakura_tap_overlay.dart';
import 'book_search_page.dart';
import 'chinese_converter.dart';
import 'font_manager.dart';
import 'illustration_lightbox_page.dart';
import 'reader_paginator.dart';
import 'reader_preferences.dart';

typedef ChapterContentLoader = Future<String> Function(Book book, Chapter chapter);

class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.db,
    required this.book,
    this.initialChapterIndex,
    this.contentLoader,
    this.sourceEngine,
    this.syncManager,
  });

  final AppDatabase db;
  final Book book;
  final int? initialChapterIndex;
  final ChapterContentLoader? contentLoader;
  final BookSourceEngine? sourceEngine;
  final SyncManager? syncManager;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  final ScrollController _scrollController = ScrollController();
  PageController _pageController = PageController();

  List<Chapter> _chapters = const [];
  int _currentIndex = 0;
  int _currentPage = 0;
  int _pendingRestoreCharOffset = 0;
  List<ReaderPageSlice> _lastPages = const [];
  bool _jumpToLastPageAfterLoad = false;
  bool _hasUnsyncedProgress = false;
  String _content = '';
  bool _loading = true;
  bool _showHud = false;
  ReaderSettings _settings = const ReaderSettings();
  Timer? _readingMinuteTimer;
  Timer? _scrollSaveDebounce;
  Timer? _remoteBannerTimer;
  ReadingProgress? _remoteJumpCandidate;

  @override
  void initState() {
    super.initState();
    SakuraTapOverlay.enterReader();
    _scrollController.addListener(_onScrollPositionChanged);
    _initReader();
    _readingMinuteTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(ReadingStatsTracker.recordMinutes(widget.db, 1)),
    );
  }

  @override
  void dispose() {
    SakuraTapOverlay.exitReader();
    _readingMinuteTimer?.cancel();
    _scrollSaveDebounce?.cancel();
    _remoteBannerTimer?.cancel();
    _scrollController.removeListener(_onScrollPositionChanged);
    if (_hasUnsyncedProgress && widget.syncManager != null) {
      unawaited(widget.syncManager!.syncSilentlyIfEnabled());
    }
    _scrollController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _onScrollPositionChanged() {
    if (_loading ||
        _settings.pageTurnMode.isPaged ||
        _content.isEmpty ||
        _chapters.isEmpty ||
        !_scrollController.hasClients) {
      return;
    }
    _scrollSaveDebounce?.cancel();
    _scrollSaveDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || !_scrollController.hasClients || _content.isEmpty) return;
      final maxExtent = _scrollController.position.maxScrollExtent;
      if (maxExtent <= 0) return;
      final ratio = (_scrollController.offset / maxExtent).clamp(0.0, 1.0);
      final offset = (ratio * _content.length).round();
      unawaited(_saveInChapterOffset(offset));
    });
  }

  int _charOffsetForPage(List<ReaderPageSlice> pages, int pageIndex) {
    if (pages.isEmpty || pageIndex <= 0) return 0;
    final limit = pageIndex.clamp(0, pages.length);
    var offset = 0;
    for (var i = 0; i < limit; i++) {
      for (final block in pages[i].blocks) {
        if (!block.isHeader && !block.isImage) {
          offset += block.text.length;
        }
      }
    }
    return offset;
  }

  int _pageIndexForCharOffset(List<ReaderPageSlice> pages, int targetOffset) {
    if (pages.isEmpty || targetOffset <= 0) return 0;
    var acc = 0;
    for (var i = 0; i < pages.length; i++) {
      var pageChars = 0;
      for (final block in pages[i].blocks) {
        if (!block.isHeader && !block.isImage) {
          pageChars += block.text.length;
        }
      }
      if (acc + pageChars > targetOffset) {
        return i;
      }
      acc += pageChars;
    }
    return pages.length - 1;
  }

  Future<List<Chapter>> _recoverLocalChaptersFromDisk() async {
    if (!widget.book.isLocal || widget.book.localPath.isEmpty) {
      return const [];
    }
    final chaptersDir = Directory(p.join(widget.book.localPath, 'chapters'));
    if (!await chaptersDir.exists()) return const [];
    final indexed = <(int, File)>[];
    final namePattern = RegExp(r'^c(\d+)\.txt$', caseSensitive: false);
    await for (final entity in chaptersDir.list()) {
      if (entity is! File) continue;
      final m = namePattern.firstMatch(p.basename(entity.path));
      if (m == null) continue;
      final idx = int.tryParse(m.group(1)!);
      if (idx != null) indexed.add((idx, entity));
    }
    if (indexed.isEmpty) return const [];
    indexed.sort((a, b) => a.$1.compareTo(b.$1));
    final recovered = <Chapter>[];
    for (var i = 0; i < indexed.length; i++) {
      final file = indexed[i].$2;
      final bytesLen = await file.length();
      recovered.add(
        Chapter(
          id: '${widget.book.id}:$i',
          bookId: widget.book.id,
          volumeName: '正文',
          chapterIndex: i,
          title: '第 ${i + 1} 节',
          cachedPath: file.path,
          cachedBytes: bytesLen,
        ),
      );
    }
    await widget.db.replaceChapters(widget.book.id, recovered);
    return recovered;
  }

  Future<void> _initReader() async {
    await FontManager.ensureAllLocalFontsLoaded();
    await ChineseConverter.ensureLoaded();
    await AppHaptics.load(widget.db);
    final settings = await ReaderSettings.load(widget.db);
    var chapters = await widget.db.getChapters(widget.book.id);
    if (chapters.isEmpty && widget.book.isLocal) {
      chapters = await _recoverLocalChaptersFromDisk();
    }
    // If an online book was synced from Wenku8 cloud shelf without chapters yet, fetch TOC on demand.
    if (chapters.isEmpty &&
        !widget.book.isLocal &&
        widget.book.localPath.startsWith('http') &&
        widget.sourceEngine != null) {
      try {
        final sources = await widget.db.getBookSources();
        final source = sources
            .where((s) => s.id == widget.book.sourceId)
            .firstOrNull;
        if (source != null) {
          final detail = await widget.sourceEngine!.fetchDetailAndToc(
            source,
            RemoteBookSummary(
              sourceId: source.id,
              title: widget.book.title,
              bookUrl: widget.book.localPath,
              author: widget.book.author,
              coverUrl: widget.book.coverUrl,
            ),
          );
          if (detail.chapters.isNotEmpty) {
            await widget.db.upsertBook(
              widget.book.copyWith(
                author: detail.book.author.isNotEmpty
                    ? detail.book.author
                    : widget.book.author,
                coverUrl: detail.book.coverUrl.isNotEmpty
                    ? detail.book.coverUrl
                    : widget.book.coverUrl,
                intro: detail.book.intro.isNotEmpty
                    ? detail.book.intro
                    : widget.book.intro,
              ),
            );
            final remapped = [
              for (final ch in detail.chapters)
                Chapter(
                  id: '${widget.book.id}:${ch.chapterIndex}',
                  bookId: widget.book.id,
                  volumeName: ch.volumeName,
                  chapterIndex: ch.chapterIndex,
                  title: ch.title,
                  url: ch.url,
                ),
            ];
            await widget.db.replaceChapters(widget.book.id, remapped);
            chapters = remapped;
          }
        }
      } catch (_) {}
    }
    final saved = await widget.db.getProgress(widget.book.id);
    final startIdx = (widget.initialChapterIndex ?? saved?.chapterIndex ?? 0)
        .clamp(0, chapters.isEmpty ? 0 : chapters.length - 1);
    final initialCharOffset =
        (widget.initialChapterIndex == null &&
                saved != null &&
                saved.chapterIndex == startIdx)
            ? saved.charOffset
            : 0;

    if (!mounted) return;
    setState(() {
      _settings = settings;
      _chapters = chapters;
      _currentIndex = startIdx;
    });

    if (chapters.isNotEmpty) {
      await _loadChapter(
        startIdx,
        initialCharOffset: initialCharOffset,
        triggerSync: false,
      );
      if (!widget.book.isLocal &&
          widget.syncManager != null &&
          widget.initialChapterIndex == null) {
        unawaited(_checkRemoteProgressPrompt(startIdx, initialCharOffset));
      }
    } else if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _checkRemoteProgressPrompt(
    int localChapterIndex,
    int localCharOffset,
  ) async {
    final manager = widget.syncManager;
    if (manager == null) return;
    final candidate = await manager.checkRemoteNewerProgress(
      widget.book.id,
      localChapterIndex: localChapterIndex,
      localCharOffset: localCharOffset,
    );
    if (!mounted || candidate == null) return;
    if (candidate.chapterIndex < 0 ||
        candidate.chapterIndex >= _chapters.length) {
      return;
    }
    setState(() => _remoteJumpCandidate = candidate);
    _remoteBannerTimer?.cancel();
    _remoteBannerTimer = Timer(const Duration(seconds: 9), () {
      if (mounted) {
        setState(() => _remoteJumpCandidate = null);
      }
    });
  }

  Future<void> _loadChapter(
    int index, {
    bool startAtLastPage = false,
    int initialCharOffset = 0,
    bool triggerSync = true,
  }) async {
    if (index < 0 || index >= _chapters.length) return;
    setState(() {
      _loading = true;
      _currentIndex = index;
      _currentPage = 0;
      _jumpToLastPageAfterLoad = startAtLastPage;
      _pendingRestoreCharOffset = startAtLastPage ? 0 : initialCharOffset;
    });

    final chapter = _chapters[index];
    String text;
    try {
      if (widget.contentLoader != null) {
        text = await widget.contentLoader!(widget.book, chapter);
      } else if (!widget.book.isLocal && widget.sourceEngine != null) {
        text = await widget.sourceEngine!.fetchChapterContent(
          widget.book,
          chapter,
        );
      } else if (chapter.cachedPath.isNotEmpty &&
          await File(chapter.cachedPath).exists()) {
        text = await File(chapter.cachedPath).readAsString();
      } else {
        text = '当前章节尚未缓存正文。';
      }
    } catch (e) {
      text = '章节加载失败：$e';
    }

    await _saveProgress(
      index,
      chapter.title,
      charOffset: initialCharOffset,
      triggerSync: triggerSync,
    );

    if (!mounted) return;
    _pageController.dispose();
    _pageController = PageController(initialPage: 0);
    setState(() {
      _content = text;
      _loading = false;
    });

    if (!_settings.pageTurnMode.isPaged) {
      final restoreOffset = _pendingRestoreCharOffset;
      _pendingRestoreCharOffset = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        if (restoreOffset > 0 && _content.isNotEmpty) {
          final maxExtent = _scrollController.position.maxScrollExtent;
          final target =
              (restoreOffset / _content.length).clamp(0.0, 1.0) * maxExtent;
          _scrollController.jumpTo(target);
        } else {
          _scrollController.jumpTo(0);
        }
      });
    } else if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _saveProgress(
    int chapterIndex,
    String chapterTitle, {
    int charOffset = 0,
    bool triggerSync = true,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await widget.db.upsertProgress(
      ReadingProgress(
        bookId: widget.book.id,
        chapterIndex: chapterIndex,
        charOffset: charOffset,
        chapterTitle: chapterTitle,
        updatedAt: now,
      ),
    );
    if (triggerSync && widget.syncManager != null) {
      _hasUnsyncedProgress = false;
      unawaited(widget.syncManager!.syncSilentlyIfEnabled());
    } else {
      _hasUnsyncedProgress = true;
    }
  }

  Future<void> _saveInChapterOffset(int charOffset) async {
    if (_chapters.isEmpty) return;
    final chapter = _chapters[_currentIndex];
    await _saveProgress(
      _currentIndex,
      chapter.title,
      charOffset: charOffset,
      triggerSync: false,
    );
  }

  Future<void> _addBookmark() async {
    if (_chapters.isEmpty) return;
    final chapter = _chapters[_currentIndex];
    final preview = _content.replaceAll('\n', ' ').trim();
    final excerpt = preview.length > 60 ? '${preview.substring(0, 60)}…' : preview;
    final now = DateTime.now().millisecondsSinceEpoch;
    await widget.db.upsertBookmark(
      Bookmark(
        id: 'bm_${widget.book.id}_${_currentIndex}_$now',
        bookId: widget.book.id,
        chapterIndex: _currentIndex,
        charOffset: 0,
        excerpt: excerpt.isEmpty ? chapter.title : excerpt,
        updatedAt: now,
      ),
    );
    if (!mounted) return;
    AppHaptics.result();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加书签：${chapter.title}')),
    );
  }

  Future<void> _updateSettings(ReaderSettings next) async {
    setState(() => _settings = next);
    await next.save(widget.db);
  }

  void _turnPage(int delta, int totalPages) {
    final target = _currentPage + delta;
    if (target < 0) {
      if (_currentIndex > 0) {
        AppHaptics.pageTurn();
        _loadChapter(_currentIndex - 1, startAtLastPage: true);
      } else {
        AppHaptics.boundary();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已经是第一章第一页了')),
        );
      }
      return;
    }
    if (target >= totalPages) {
      if (_currentIndex + 1 < _chapters.length) {
        AppHaptics.pageTurn();
        _loadChapter(_currentIndex + 1);
      } else {
        AppHaptics.boundary();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已经是最后一章了')),
        );
      }
      return;
    }

    if (!_pageController.hasClients) return;
    AppHaptics.pageTurn();
    if (_settings.pageTurnMode == ReaderPageTurnMode.none ||
        AppHaptics.current.reduceMotion) {
      _pageController.jumpToPage(target);
    } else if (_settings.pageTurnMode == ReaderPageTurnMode.cover) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    } else {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  File? _resolveIllustrationFile(String token) {
    if (widget.book.localPath.isEmpty) return null;
    final safeKey = sha256.convert(utf8.encode(token)).toString().substring(0, 16);
    final ext = p.posix.extension(token).toLowerCase();
    final candidate = File(
      p.join(widget.book.localPath, 'images', '$safeKey${ext.isEmpty ? '.img' : ext}'),
    );
    return candidate.existsSync() ? candidate : null;
  }

  List<IllustrationEntry> _extractChapterIllustrations(
    List<String> paragraphs, {
    String? preloadedToken,
    Uint8List? preloadedBytes,
  }) {
    final regex = RegExp(r'^\[IMG:(.+)\]$');
    final entries = <IllustrationEntry>[];
    for (final line in paragraphs) {
      final m = regex.firstMatch(line);
      if (m == null) continue;
      final token = m.group(1)!;
      entries.add(
        IllustrationEntry(
          token: token,
          localFile: token.startsWith('http') ? null : _resolveIllustrationFile(token),
          preloadedBytes: token == preloadedToken ? preloadedBytes : null,
        ),
      );
    }
    return entries;
  }

  void _openChapterIllustrationLightbox({
    required List<String> paragraphs,
    String? focusToken,
    Uint8List? preloadedBytes,
  }) {
    final entries = _extractChapterIllustrations(
      paragraphs,
      preloadedToken: focusToken,
      preloadedBytes: preloadedBytes,
    );
    if (entries.isEmpty) return;
    final idx = focusToken == null
        ? 0
        : entries.indexWhere((e) => e.token == focusToken).clamp(0, entries.length - 1);
    final chapter = _chapters.isNotEmpty ? _chapters[_currentIndex] : null;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => IllustrationLightboxPage(
          title: chapter?.title ?? widget.book.title,
          entries: entries,
          initialIndex: idx,
          sourceEngine: widget.sourceEngine,
          sourceId: widget.book.sourceId,
        ),
      ),
    );
  }

  Future<void> _openTocSheet() async {
    if (_chapters.isEmpty) return;
    final currentVolume = _chapters[_currentIndex].volumeName;
    final volumeOrder = <String>[];
    final byVolume = <String, List<Chapter>>{};
    for (final ch in _chapters) {
      if (!byVolume.containsKey(ch.volumeName)) {
        volumeOrder.add(ch.volumeName);
        byVolume[ch.volumeName] = [];
      }
      byVolume[ch.volumeName]!.add(ch);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.92,
        builder: (context, scrollController) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '目录（共 ${_chapters.length} 章）',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭目录',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                itemCount: volumeOrder.length,
                itemBuilder: (context, vIdx) {
                  final volName = volumeOrder[vIdx];
                  final volChapters = byVolume[volName]!;
                  final isCurrentVol = volName == currentVolume;
                  return ExpansionTile(
                    initiallyExpanded: isCurrentVol || volumeOrder.length == 1,
                    title: Text(
                      volName,
                      style: TextStyle(
                        fontWeight: isCurrentVol ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    subtitle: Text('${volChapters.length} 章'),
                    children: [
                      for (final ch in volChapters)
                        ListTile(
                          dense: true,
                          selected: ch.chapterIndex == _currentIndex,
                          title: Text(ch.title),
                          trailing: ch.chapterIndex == _currentIndex
                              ? const Icon(Icons.bookmark_rounded, size: 18)
                              : null,
                          onTap: () {
                            Navigator.pop(context);
                            _loadChapter(ch.chapterIndex);
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openTypographySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.78,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '排版、字体与翻页',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text('完成'),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('翻页方式'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in ReaderPageTurnMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: _settings.pageTurnMode == mode,
                        onSelected: (_) {
                          setModalState(() {});
                          _updateSettings(_settings.copyWith(pageTurnMode: mode));
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('字体'),
                    TextButton.icon(
                      onPressed: () async {
                        Navigator.pop(context);
                        await Navigator.of(this.context).push(
                          MaterialPageRoute<void>(
                            builder: (context) => FontSettingsPage(db: widget.db),
                          ),
                        );
                        final reloaded = await ReaderSettings.load(widget.db);
                        if (!mounted) return;
                        setState(() => _settings = reloaded);
                      },
                      icon: const Icon(Icons.font_download_outlined, size: 16),
                      label: const Text('更多 / 导入字体'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in FontManager.builtinFonts.take(3))
                      ChoiceChip(
                        label: Text(
                          f.label.replaceAll('（已内置）', ''),
                          style: TextStyle(fontFamily: f.flutterFamily),
                        ),
                        selected: _settings.fontFamilyId == f.id,
                        onSelected: (_) {
                          setModalState(() {});
                          _updateSettings(_settings.copyWith(fontFamilyId: f.id));
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                _sliderRow(
                  label: '字号',
                  min: 14,
                  max: 28,
                  divisions: 14,
                  value: _settings.fontSize,
                  display: _settings.fontSize.toStringAsFixed(0),
                  onChanged: (v) {
                    setModalState(() {});
                    _updateSettings(_settings.copyWith(fontSize: v));
                  },
                ),
                _sliderRow(
                  label: '行距',
                  min: 1.4,
                  max: 2.2,
                  divisions: 8,
                  value: _settings.lineHeight,
                  display: _settings.lineHeight.toStringAsFixed(1),
                  onChanged: (v) {
                    setModalState(() {});
                    _updateSettings(_settings.copyWith(lineHeight: v));
                  },
                ),
                _sliderRow(
                  label: '段距',
                  min: 4,
                  max: 28,
                  divisions: 12,
                  value: _settings.paragraphSpacing,
                  display: _settings.paragraphSpacing.toStringAsFixed(0),
                  onChanged: (v) {
                    setModalState(() {});
                    _updateSettings(_settings.copyWith(paragraphSpacing: v));
                  },
                ),
                _sliderRow(
                  label: '边距',
                  min: 12,
                  max: 36,
                  divisions: 6,
                  value: _settings.horizontalPadding,
                  display: _settings.horizontalPadding.toStringAsFixed(0),
                  onChanged: (v) {
                    setModalState(() {});
                    _updateSettings(_settings.copyWith(horizontalPadding: v));
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('段落首行缩进两格'),
                  value: _settings.firstLineIndent,
                  onChanged: (v) {
                    setModalState(() {});
                    _updateSettings(_settings.copyWith(firstLineIndent: v));
                  },
                ),
                const SizedBox(height: 8),
                const Text('简繁转换'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in ChineseConvertMode.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: _settings.chineseConvert == mode,
                        onSelected: (_) {
                          setModalState(() {});
                          _updateSettings(
                            _settings.copyWith(chineseConvert: mode),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('纸张配色'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in ReaderThemePreset.values)
                      ChoiceChip(
                        label: Text(preset.label),
                        selected: _settings.theme == preset,
                        onSelected: (_) {
                          setModalState(() {});
                          _updateSettings(_settings.copyWith(theme: preset));
                        },
                      ),
                  ],
                ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double min,
    required double max,
    required int divisions,
    required double value,
    required String display,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(width: 48, child: Text(label)),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            divisions: divisions,
            value: value,
            label: display,
            onChanged: (v) {
              AppHaptics.sliderTick();
              onChanged(v);
            },
          ),
        ),
        SizedBox(width: 34, child: Text(display)),
      ],
    );
  }

  TextStyle _bodyStyle(ReaderThemePreset palette) => TextStyle(
    fontFamily: _settings.resolvedFontFamily,
    fontSize: _settings.fontSize,
    height: _settings.lineHeight,
    color: palette.text,
  );

  TextStyle _titleStyle(ReaderThemePreset palette) => TextStyle(
    fontFamily: _settings.resolvedFontFamily,
    fontSize: _settings.fontSize + 4,
    fontWeight: FontWeight.w700,
    color: palette.text,
    height: 1.35,
  );

  @override
  Widget build(BuildContext context) {
    final palette = _settings.theme;
    final chapter = _chapters.isNotEmpty ? _chapters[_currentIndex] : null;
    final zhMode = _settings.chineseConvert;
    final paragraphs = _content
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) => ChineseConverter.convert(line, zhMode))
        .toList();
    final hasIllustrations = paragraphs.any(
      (line) => line.startsWith('[IMG:') && line.endsWith(']'),
    );

    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        children: [
          SafeArea(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _settings.pageTurnMode.isPaged
                    ? _buildPagedBody(chapter, paragraphs, palette)
                    : _buildScrollBody(chapter, paragraphs, palette),
          ),
          if (_showHud)
            _buildTopBar(
              chapter,
              hasIllustrations: hasIllustrations,
              paragraphs: paragraphs,
            ),
          if (_showHud) _buildBottomBar(),
          if (!_showHud && _remoteJumpCandidate != null)
            _buildRemoteJumpBanner(_remoteJumpCandidate!),
        ],
      ),
    );
  }

  Widget _buildRemoteJumpBanner(ReadingProgress candidate) {
    final tokens = AppThemeTokens.of(context);
    final cs = Theme.of(context).colorScheme;
    final label = candidate.chapterTitle.trim().isNotEmpty
        ? candidate.chapterTitle.trim()
        : '第 ${candidate.chapterIndex + 1} 章';

    return Positioned(
      left: 16,
      right: 16,
      bottom: 44,
      child: SafeArea(
        top: false,
        child: Material(
          elevation: 6,
          color: tokens.navSurface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: tokens.navBorderColor.withValues(alpha: 0.85),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.cloud_done_outlined, size: 18, color: cs.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '检测到其他设备有更新进度',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '已读至「$label」',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: () {
                    _remoteBannerTimer?.cancel();
                    setState(() => _remoteJumpCandidate = null);
                    unawaited(
                      _loadChapter(
                        candidate.chapterIndex,
                        initialCharOffset: candidate.charOffset,
                        triggerSync: false,
                      ),
                    );
                  },
                  child: const Text('跳转'),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '忽略',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    _remoteBannerTimer?.cancel();
                    setState(() => _remoteJumpCandidate = null);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScrollBody(
    Chapter? chapter,
    List<String> paragraphs,
    ReaderThemePreset palette,
  ) {
    final zhMode = _settings.chineseConvert;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => setState(() => _showHud = !_showHud),
      child: ListView(
        controller: _scrollController,
        padding: EdgeInsets.fromLTRB(
          _settings.horizontalPadding,
          28,
          _settings.horizontalPadding,
          48,
        ),
        children: [
          if (chapter != null) ...[
            Text(
              ChineseConverter.convert(chapter.volumeName, zhMode),
              style: TextStyle(
                fontFamily: _settings.resolvedFontFamily,
                fontSize: 12,
                color: palette.secondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              ChineseConverter.convert(chapter.title, zhMode),
              style: _titleStyle(palette),
            ),
            const SizedBox(height: 20),
          ],
          for (final block in paragraphs)
            _buildContentBlock(block, palette, paragraphs),
          const SizedBox(height: 36),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              OutlinedButton(
                onPressed: _currentIndex > 0
                    ? () => _loadChapter(_currentIndex - 1)
                    : null,
                child: const Text('上一章'),
              ),
              Text(
                '${_currentIndex + 1} / ${_chapters.length}',
                style: TextStyle(fontSize: 12, color: palette.secondary),
              ),
              FilledButton(
                onPressed: _currentIndex + 1 < _chapters.length
                    ? () => _loadChapter(_currentIndex + 1)
                    : null,
                child: const Text('下一章'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPagedBody(
    Chapter? chapter,
    List<String> paragraphs,
    ReaderThemePreset palette,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth =
            (constraints.maxWidth - _settings.horizontalPadding * 2).clamp(
              100.0,
              2000.0,
            );
        const topPad = 18.0;
        const footerHeight = 32.0;
        const bottomPad = 12.0;
        final contentHeight =
            (constraints.maxHeight - topPad - footerHeight - bottomPad).clamp(
              120.0,
              4000.0,
            );

        final zhMode = _settings.chineseConvert;
        final pages = ReaderPaginator.paginate(
          volumeName: ChineseConverter.convert(chapter?.volumeName ?? '', zhMode),
          chapterTitle: ChineseConverter.convert(chapter?.title ?? '', zhMode),
          paragraphs: paragraphs,
          bodyStyle: _bodyStyle(palette),
          titleStyle: _titleStyle(palette),
          volumeStyle: TextStyle(
            fontFamily: _settings.resolvedFontFamily,
            fontSize: 12,
            color: palette.secondary,
          ),
          paragraphSpacing: _settings.paragraphSpacing,
          firstLineIndent: _settings.firstLineIndent,
          maxWidth: contentWidth,
          maxHeight: contentHeight,
          textScaler: MediaQuery.textScalerOf(context),
        );
        _lastPages = pages;

        if (_jumpToLastPageAfterLoad) {
          _jumpToLastPageAfterLoad = false;
          _pendingRestoreCharOffset = 0;
          final lastIdx = (pages.length - 1).clamp(0, pages.length - 1);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pageController.hasClients) {
              _pageController.jumpToPage(lastIdx);
              setState(() => _currentPage = lastIdx);
            }
          });
        } else if (_pendingRestoreCharOffset > 0) {
          final targetPage = _pageIndexForCharOffset(
            pages,
            _pendingRestoreCharOffset,
          );
          _pendingRestoreCharOffset = 0;
          if (targetPage > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _pageController.hasClients) {
                _pageController.jumpToPage(targetPage);
                setState(() => _currentPage = targetPage);
              }
            });
          }
        } else if (_currentPage >= pages.length) {
          final clamped = pages.length - 1;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pageController.hasClients) {
              _pageController.jumpToPage(clamped);
              setState(() => _currentPage = clamped);
            }
          });
        }

        final safePage = _currentPage.clamp(0, pages.length - 1);

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (details) {
            final dx = details.localPosition.dx;
            final w = constraints.maxWidth;
            if (_showHud) {
              setState(() => _showHud = false);
              return;
            }
            if (_settings.tapToTurnPage) {
              if (dx < w * 0.30) {
                _turnPage(-1, pages.length);
                return;
              }
              if (dx > w * 0.70) {
                _turnPage(1, pages.length);
                return;
              }
            }
            setState(() => _showHud = !_showHud);
          },
          child: Column(
            children: [
              Expanded(
                child: NotificationListener<OverscrollNotification>(
                  onNotification: (notification) {
                    if (notification.overscroll > 28 &&
                        safePage == pages.length - 1 &&
                        _currentIndex + 1 < _chapters.length) {
                      _loadChapter(_currentIndex + 1);
                    } else if (notification.overscroll < -28 &&
                        safePage == 0 &&
                        _currentIndex > 0) {
                      _loadChapter(_currentIndex - 1, startAtLastPage: true);
                    }
                    return false;
                  },
                  child: PageView.builder(
                    controller: _pageController,
                    physics: _settings.pageTurnMode == ReaderPageTurnMode.none
                        ? const NeverScrollableScrollPhysics()
                        : const ClampingScrollPhysics(),
                    itemCount: pages.length,
                    onPageChanged: (idx) {
                      setState(() => _currentPage = idx);
                      final offset = _charOffsetForPage(_lastPages, idx);
                      unawaited(_saveInChapterOffset(offset));
                    },
                    itemBuilder: (context, pageIndex) {
                      final slice = pages[pageIndex];
                      return Padding(
                        padding: EdgeInsets.fromLTRB(
                          _settings.horizontalPadding,
                          topPad,
                          _settings.horizontalPadding,
                          bottomPad,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final block in slice.blocks)
                              _buildPagedBlock(block, palette, paragraphs),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              SizedBox(
                height: footerHeight,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: _settings.horizontalPadding,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          chapter?.title ?? widget.book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: _settings.resolvedFontFamily,
                            fontSize: 11,
                            color: palette.secondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '第 ${safePage + 1}/${pages.length} 页 · 章 ${_currentIndex + 1}/${_chapters.length}',
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.secondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPagedBlock(
    ReaderPageBlock block,
    ReaderThemePreset palette,
    List<String> paragraphs,
  ) {
    if (block.isHeader) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (block.volumeName.isNotEmpty) ...[
              Text(
                block.volumeName,
                style: TextStyle(
                  fontFamily: _settings.resolvedFontFamily,
                  fontSize: 12,
                  color: palette.secondary,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(block.chapterTitle, style: _titleStyle(palette)),
          ],
        ),
      );
    }
    if (block.isImage) {
      return Expanded(
        child: Center(
          child: _buildIllustrationWidget(block.text, palette, paragraphs),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: _settings.paragraphSpacing),
      child: Text(block.text, style: _bodyStyle(palette)),
    );
  }

  Widget _buildIllustrationWidget(
    String token,
    ReaderThemePreset palette,
    List<String> paragraphs,
  ) {
    if ((token.startsWith('http://') || token.startsWith('https://')) &&
        widget.sourceEngine != null) {
      return FutureBuilder<Uint8List?>(
        future: widget.sourceEngine!.fetchIllustrationBytes(
          token,
          sourceId: widget.book.sourceId,
        ),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null) {
            return Text(
              snapshot.connectionState == ConnectionState.waiting
                  ? '[插图加载中…]'
                  : '[插图加载失败]',
              style: TextStyle(fontSize: 12, color: palette.secondary),
            );
          }
          return GestureDetector(
            onTap: () => _openChapterIllustrationLightbox(
              paragraphs: paragraphs,
              focusToken: token,
              preloadedBytes: bytes,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          );
        },
      );
    }
    final file = _resolveIllustrationFile(token);
    if (file != null) {
      return GestureDetector(
        onTap: () => _openChapterIllustrationLightbox(
          paragraphs: paragraphs,
          focusToken: token,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(file, fit: BoxFit.contain),
        ),
      );
    }
    return Text(
      '[插图未缓存：$token]',
      style: TextStyle(fontSize: 12, color: palette.secondary),
    );
  }

  Widget _buildContentBlock(
    String block,
    ReaderThemePreset palette,
    List<String> paragraphs,
  ) {
    final imgMatch = RegExp(r'^\[IMG:(.+)\]$').firstMatch(block);
    if (imgMatch != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: _buildIllustrationWidget(imgMatch.group(1)!, palette, paragraphs),
      );
    }

    final formatted = (_settings.firstLineIndent && !block.startsWith('　'))
        ? '　　$block'
        : block;
    return Padding(
      padding: EdgeInsets.only(bottom: _settings.paragraphSpacing),
      child: Text(formatted, style: _bodyStyle(palette)),
    );
  }

  Widget _buildTopBar(
    Chapter? chapter, {
    required bool hasIllustrations,
    required List<String> paragraphs,
  }) {
    final tokens = AppThemeTokens.of(context);
    final fx = AppHaptics.current;
    final blur = fx.lowPerformanceMode ? 0.0 : fx.glassBlur;
    final barContent = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Row(
          children: [
            IconButton(
              tooltip: '返回书架',
              icon: const Icon(Icons.chevron_left_rounded, size: 26),
              onPressed: () => Navigator.pop(context),
            ),
            Expanded(
              child: Text(
                chapter?.title ?? widget.book.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (hasIllustrations)
              IconButton(
                tooltip: '本章插图画集',
                icon: const Icon(Icons.photo_library_outlined),
                onPressed: () => _openChapterIllustrationLightbox(
                  paragraphs: paragraphs,
                ),
              ),
            IconButton(
              tooltip: '书内搜索',
              icon: const Icon(Icons.search_rounded),
              onPressed: _chapters.isEmpty
                  ? null
                  : () async {
                      final targetChapter = await Navigator.of(context).push<int>(
                        MaterialPageRoute<int>(
                          builder: (context) => BookSearchPage(
                            book: widget.book,
                            chapters: _chapters,
                            cacheManager: widget.sourceEngine?.cacheManager,
                          ),
                        ),
                      );
                      if (targetChapter != null && mounted) {
                        setState(() => _showHud = false);
                        await _loadChapter(targetChapter);
                      }
                    },
            ),
            if (!widget.book.isLocal &&
                widget.sourceEngine != null &&
                _chapters.isNotEmpty)
              IconButton(
                tooltip: '按卷缓存',
                icon: const Icon(Icons.download_for_offline_outlined),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (context) => SizedBox(
                    height: MediaQuery.of(context).size.height * 0.68,
                    child: VolumeCacheSheet(
                      book: widget.book,
                      chapters: _chapters,
                      sourceEngine: widget.sourceEngine!,
                    ),
                  ),
                ),
              ),
            IconButton(
              tooltip: '添加书签',
              icon: const Icon(Icons.bookmark_add_outlined),
              onPressed: _addBookmark,
            ),
          ],
        ),
      ),
    );

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Material(
            color: tokens.navSurface.withValues(alpha: fx.glassOpacity),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: tokens.navBorderColor.withValues(alpha: 0.75),
                    width: 0.8,
                  ),
                ),
              ),
              child: barContent,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final tokens = AppThemeTokens.of(context);
    final fx = AppHaptics.current;
    final blur = fx.lowPerformanceMode ? 0.0 : fx.glassBlur;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          TextButton.icon(
            onPressed: _openTocSheet,
            icon: const Icon(Icons.list_rounded),
            label: const Text('目录'),
          ),
          TextButton.icon(
            onPressed: _openTypographySheet,
            icon: const Icon(Icons.text_fields_rounded),
            label: const Text('排版'),
          ),
          TextButton.icon(
            onPressed: _currentIndex + 1 < _chapters.length
                ? () => _loadChapter(_currentIndex + 1)
                : null,
            icon: const Icon(Icons.skip_next_rounded),
            label: const Text('下一章'),
          ),
        ],
      ),
    );

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        child: Container(
          decoration: BoxDecoration(
            color: tokens.navSurface.withValues(alpha: fx.glassOpacity),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: tokens.navBorderColor.withValues(alpha: 0.8),
              width: 0.9,
            ),
            boxShadow: fx.lowPerformanceMode
                ? const []
                : [
                    BoxShadow(
                      color: tokens.cardShadowColor,
                      blurRadius: tokens.cardShadowBlur,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: blur > 0.5
                ? BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                    child: Material(color: Colors.transparent, child: row),
                  )
                : Material(color: Colors.transparent, child: row),
          ),
        ),
      ),
    );
  }
}
