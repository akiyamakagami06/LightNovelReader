import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/book_source_rule.dart';
import '../../data/source/wenku_native_service.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../discover/reviews_page.dart';
import '../discover/web_action_page.dart';
import '../reader/book_search_page.dart';
import '../reader/reader_page.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cover_image.dart';
import '../widgets/editorial_widgets.dart';
import 'volume_cache_sheet.dart';

/// Unified native Book Detail page for BOTH local books (TXT/EPUB)
/// and online books (opened from either Bookshelf or Discover).
class BookDetailPage extends StatefulWidget {
  const BookDetailPage({
    super.key,
    required this.db,
    this.book,
    this.remoteSummary,
    this.remoteSource,
    this.sourceEngine,
    this.syncManager,
    this.onShelfChanged,
  }) : assert(book != null || (remoteSummary != null && remoteSource != null));

  final AppDatabase db;
  final Book? book;
  final RemoteBookSummary? remoteSummary;
  final BookSource? remoteSource;
  final BookSourceEngine? sourceEngine;
  final SyncManager? syncManager;
  final VoidCallback? onShelfChanged;

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  Book? _book;
  List<Chapter> _chapters = const [];
  ReadingProgress? _progress;
  BookSource? _source;
  bool _inShelf = false;
  bool _loading = true;
  bool _syncingRemote = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    if (widget.book != null) {
      final freshBook = await widget.db.getBook(widget.book!.id) ?? widget.book!;
      final chapters = await widget.db.getChapters(freshBook.id);
      final progress = await widget.db.getProgress(freshBook.id);
      BookSource? source = widget.remoteSource;
      if (!freshBook.isLocal && source == null) {
        final allSources = await widget.db.getBookSources();
        source = allSources.where((s) => s.id == freshBook.sourceId).firstOrNull;
      }
      if (!mounted) return;
      setState(() {
        _book = freshBook;
        _chapters = chapters;
        _progress = progress;
        _source = source;
        _inShelf = freshBook.inShelf;
        _loading = false;
      });
      if (!freshBook.isLocal &&
          source != null &&
          widget.sourceEngine != null &&
          freshBook.localPath.startsWith('http') &&
          (chapters.isEmpty || freshBook.intro.isEmpty)) {
        await _refreshOnlineDetail(source, summaryUrl: freshBook.localPath);
      }
      return;
    }

    // Opened from Discover with RemoteBookSummary
    final summary = widget.remoteSummary!;
    final source = widget.remoteSource!;
    _source = source;
    await _refreshOnlineDetail(source, summary: summary, initialLoad: true);
  }

  Future<void> _refreshOnlineDetail(
    BookSource source, {
    RemoteBookSummary? summary,
    String? summaryUrl,
    bool initialLoad = false,
  }) async {
    if (_syncingRemote || widget.sourceEngine == null) return;
    setState(() {
      _syncingRemote = true;
      if (initialLoad) _error = null;
    });
    try {
      final targetSummary = summary ??
          RemoteBookSummary(
            sourceId: source.id,
            title: _book?.title ?? '',
            bookUrl: summaryUrl ?? _book?.localPath ?? '',
            author: _book?.author ?? '',
            coverUrl: _book?.coverUrl ?? '',
            intro: _book?.intro ?? '',
          );

      final detail = await widget.sourceEngine!.fetchDetailAndToc(
        source,
        targetSummary,
      );
      final existing = await widget.db.getBook(detail.book.id);
      final inShelf = existing?.inShelf == true && existing?.deleted != true;
      final progress = existing != null
          ? await widget.db.getProgress(existing.id)
          : null;

      final mergedBook = (existing ?? detail.book).copyWith(
        title: detail.book.title.isNotEmpty ? detail.book.title : existing?.title,
        author: detail.book.author.isNotEmpty
            ? detail.book.author
            : existing?.author,
        coverUrl: detail.book.coverUrl.isNotEmpty
            ? detail.book.coverUrl
            : existing?.coverUrl,
        intro: detail.book.intro.isNotEmpty ? detail.book.intro : existing?.intro,
        localPath: targetSummary.bookUrl,
        inShelf: inShelf,
      );

      final remappedChapters = [
        for (final ch in detail.chapters)
          Chapter(
            id: '${mergedBook.id}:${ch.chapterIndex}',
            bookId: mergedBook.id,
            volumeName: ch.volumeName,
            chapterIndex: ch.chapterIndex,
            title: ch.title,
            url: ch.url,
          ),
      ];

      if (inShelf) {
        await widget.db.upsertBook(mergedBook);
        if (remappedChapters.isNotEmpty) {
          await widget.db.replaceChapters(mergedBook.id, remappedChapters);
        }
      }

      if (!mounted) return;
      setState(() {
        _book = mergedBook;
        _chapters = remappedChapters.isNotEmpty ? remappedChapters : _chapters;
        _progress = progress ?? _progress;
        _inShelf = inShelf;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (initialLoad) {
        setState(() {
          _error = '加载详情失败：${'$e'.replaceFirst('FormatException: ', '')}';
          _loading = false;
        });
      }
    } finally {
      if (mounted) setState(() => _syncingRemote = false);
    }
  }

  Future<void> _addToLocalShelf({bool showSnack = true}) async {
    final book = _book;
    if (book == null) return;
    final saved = book.copyWith(
      inShelf: true,
      deleted: false,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await widget.db.upsertBook(saved);
    if (_chapters.isNotEmpty) {
      await widget.db.replaceChapters(saved.id, _chapters);
    }
    widget.onShelfChanged?.call();
    if (!mounted) return;
    setState(() {
      _book = saved;
      _inShelf = true;
    });
    if (showSnack) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已加入本地书架：《${saved.title}》')),
      );
    }
  }

  Future<void> _openReader({int? chapterIndex}) async {
    final book = _book;
    if (book == null) return;
    if (!_inShelf) {
      await _addToLocalShelf(showSnack: false);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ReaderPage(
          db: widget.db,
          book: _book!,
          initialChapterIndex: chapterIndex,
          sourceEngine: widget.sourceEngine,
          syncManager: widget.syncManager,
        ),
      ),
    );
    await _loadData();
  }

  Future<void> _runWenkuAction(String kind, int aid) async {
    if (_source == null || widget.sourceEngine == null) return;
    final service = WenkuNativeService(widget.sourceEngine!);
    try {
      final msg = kind == 'vote'
          ? await service.voteBook(_source!, aid)
          : await service.addToCloudShelf(_source!, aid);

      // Respect user preference: automatically add to local shelf on cloud favorite.
      if (kind == 'shelf' && !_inShelf) {
        final autoAdd = await widget.db.getSetting('shelf.autoAddOnCloudFav');
        if (autoAdd == null || autoAdd == 'true') {
          await _addToLocalShelf(showSnack: false);
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('操作失败：${'$e'.replaceFirst('FormatException: ', '')}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final book = _book;
    final bookUrl = book?.localPath ?? widget.remoteSummary?.bookUrl ?? '';
    final aid = book != null && !book.isLocal && book.sourceId == 'wenku8_web'
        ? WenkuNativeService.extractAid(bookUrl)
        : null;

    final volumeOrder = <String>[];
    final byVolume = <String, List<Chapter>>{};
    for (final ch in _chapters) {
      if (!byVolume.containsKey(ch.volumeName)) {
        volumeOrder.add(ch.volumeName);
        byVolume[ch.volumeName] = [];
      }
      byVolume[ch.volumeName]!.add(ch);
    }
    final currentIndex = _progress?.chapterIndex ?? 0;
    final currentVolume = _chapters.isNotEmpty
        ? _chapters[currentIndex.clamp(0, _chapters.length - 1)].volumeName
        : '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('图书详情'),
        actions: [
          if (book != null && _chapters.isNotEmpty)
            IconButton(
              tooltip: '书内搜索',
              icon: const Icon(Icons.search_rounded),
              onPressed: () async {
                final targetChapter = await Navigator.of(context).push<int>(
                  MaterialPageRoute<int>(
                    builder: (context) => BookSearchPage(
                      book: book,
                      chapters: _chapters,
                      cacheManager: widget.sourceEngine?.cacheManager,
                    ),
                  ),
                );
                if (targetChapter != null && mounted) {
                  await _openReader(chapterIndex: targetChapter);
                }
              },
            ),
          if (book != null &&
              !book.isLocal &&
              widget.sourceEngine != null &&
              _chapters.isNotEmpty)
            IconButton(
              tooltip: '按卷离线预缓存',
              icon: const Icon(Icons.download_for_offline_outlined),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (context) => SizedBox(
                  height: MediaQuery.of(context).size.height * 0.68,
                  child: VolumeCacheSheet(
                    book: book,
                    chapters: _chapters,
                    sourceEngine: widget.sourceEngine!,
                  ),
                ),
              ),
            ),
          if (book != null && !book.isLocal && _source != null)
            IconButton(
              tooltip: '刷新目录与简介',
              onPressed: _syncingRemote
                  ? null
                  : () => _refreshOnlineDetail(_source!),
              icon: _syncingRemote
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || book == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error ?? '未能加载书籍详情', textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _loadData,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('重试加载'),
                        ),
                      ],
                    ),
                  ),
                )
              : Builder(
                  builder: (context) {
                    final tokens = AppThemeTokens.of(context);
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(18, 6, 18, 40),
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              tokens.cardRadius,
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                tokens.heroGlowStart,
                                tokens.visualStyle == AppVisualStyle.ambient
                                    ? tokens.heroGlowMid
                                    : tokens.cardSurface,
                              ],
                            ),
                            border: tokens.showCardBorder
                                ? Border.all(color: tokens.cardBorderColor)
                                : null,
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 108,
                                height: 156,
                                child: GalleryBookCover(
                                  coverUrl: book.coverUrl,
                                  title: book.title,
                                  author: book.author,
                                  sourceId: book.sourceId,
                                  isLocal: book.isLocal,
                                  catalogCode:
                                      GalleryBookCover.formatCatalogCode(
                                        book.id,
                                        book.isLocal,
                                        0,
                                        localPath: book.localPath,
                                      ),
                                  showJacketFrame:
                                      tokens.visualStyle !=
                                      AppVisualStyle.minimal,
                                  sourceEngine: widget.sourceEngine,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      book.title,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            height: 1.25,
                                          ),
                                    ),
                                    if (cleanBookAuthor(
                                      book.author,
                                      book.title,
                                    ).isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: widget.remoteSummary != null
                                            ? () => Navigator.of(context).pop(
                                                cleanBookAuthor(
                                                  book.author,
                                                  book.title,
                                                ),
                                              )
                                            : null,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                cleanBookAuthor(
                                                  book.author,
                                                  book.title,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: scheme.primary,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (widget.remoteSummary !=
                                                null) ...[
                                              const SizedBox(width: 4),
                                              Icon(
                                                Icons.search_rounded,
                                                size: 14,
                                                color: scheme.primary,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        Chip(
                                          label: Text(
                                            book.isLocal
                                                ? '本地电子书'
                                                : (_source?.name ??
                                                    book.sourceId),
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                            ),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        Chip(
                                          label: Text(
                                            '共 ${_chapters.length} 章',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                            ),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        // Primary actions: shelf + read
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed:
                                      _inShelf ? null : _addToLocalShelf,
                                  icon: Icon(
                                    _inShelf
                                        ? Icons.check_rounded
                                        : Icons.add_rounded,
                                    size: 18,
                                  ),
                                  label: Text(_inShelf ? '已在书架' : '加入书架'),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed:
                                        _chapters.isEmpty && book.isLocal
                                            ? null
                                            : () => _openReader(),
                                    icon: const Icon(
                                      Icons.menu_book_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _progress != null ? '继续阅读' : '开始阅读',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        const EditorialSectionHeader(
                          index: '01',
                          englishLabel: 'SYNOPSIS',
                          title: '内容简介',
                        ),
                        const SizedBox(height: 10),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              book.intro.trim().isNotEmpty
                                  ? book.intro.trim()
                                  : (book.isLocal
                                      ? '本地导入书籍（共 ${_chapters.length} 章，原始文件未附带简介信息）。'
                                      : (_syncingRemote
                                          ? '正在加载简介…'
                                          : '暂无简介，可点右上角刷新获取。')),
                              style: const TextStyle(height: 1.65),
                            ),
                          ),
                        ),
                        ..._buildSourceActionPills(
                          context,
                          book,
                          aid,
                          bookUrl,
                        ),
                        const SizedBox(height: 24),
                        EditorialSectionHeader(
                          index: '02',
                          englishLabel: 'VOLUMES',
                          title: '分卷目录（共 ${_chapters.length} 章）',
                        ),
                        const SizedBox(height: 10),
                        if (_chapters.isEmpty)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                _syncingRemote
                                    ? '正在加载分卷目录…'
                                    : '暂无目录，点右上角刷新或直接点击开始阅读。',
                              ),
                            ),
                          )
                        else
                          Card(
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (final volName in volumeOrder)
                                  ExpansionTile(
                                    initiallyExpanded:
                                        volName == currentVolume ||
                                        volumeOrder.length == 1,
                                    title: Text(
                                      volName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${byVolume[volName]!.length} 章',
                                    ),
                                    children: [
                                      for (final ch in byVolume[volName]!)
                                        ListTile(
                                          dense: true,
                                          selected:
                                              ch.chapterIndex == currentIndex &&
                                              _progress != null,
                                          title: Text(ch.title),
                                          onTap: () => _openReader(
                                            chapterIndex: ch.chapterIndex,
                                          ),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                      ],
                    );
                  },
                ),
    );
  }

  List<Widget> _buildSourceActionPills(
    BuildContext context,
    Book book,
    int? aid,
    String bookUrl,
  ) {
    if (book.isLocal || _source == null || widget.sourceEngine == null) {
      return const [];
    }
    if (aid != null) {
      return [
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.cloud_upload_outlined, size: 16),
              label: const Text('云端收藏'),
              onPressed: () => _runWenkuAction('shelf', aid),
            ),
            ActionChip(
              avatar: const Icon(Icons.thumb_up_alt_outlined, size: 16),
              label: const Text('推荐作品'),
              onPressed: () => _runWenkuAction('vote', aid),
            ),
            ActionChip(
              avatar: const Icon(Icons.forum_outlined, size: 16),
              label: const Text('评论'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => ReviewsPage(
                    engine: widget.sourceEngine!,
                    source: _source!,
                    bookTitle: book.title,
                    aid: aid,
                  ),
                ),
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.flag_outlined, size: 16),
              label: const Text('举报 / 纠错'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => WebActionPage(
                    title: '${book.title} · 举报 / 纠错',
                    url: 'https://www.wenku8.net/newmessage.php?tosys=1&title=Book%20$aid',
                  ),
                ),
              ),
            ),
          ],
        ),
      ];
    }

    List<SourceAction> actions = const [];
    try {
      actions = BookSourceRule.fromJsonString(_source!.ruleJson).bookActions;
    } catch (_) {}
    if (actions.isEmpty) return const [];

    return [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final act in actions)
            ActionChip(
              avatar: const Icon(Icons.open_in_browser_rounded, size: 16),
              label: Text(act.label),
              onPressed: () {
                final targetUrl = act.resolveUrl(bookUrl: bookUrl);
                if (targetUrl.isEmpty) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => WebActionPage(
                      title: '${book.title} · ${act.label}',
                      url: targetUrl,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    ];
  }
}
