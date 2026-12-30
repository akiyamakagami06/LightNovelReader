import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/wenku_native_service.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../discover/reviews_page.dart';
import '../discover/web_action_page.dart';
import '../reader/reader_page.dart';
import '../widgets/book_cover_image.dart';

/// Unified native Book Detail page for BOTH local books (TXT/EPUB)
/// and online books (Wenku8 / Linovel / custom sources).
class BookDetailPage extends StatefulWidget {
  const BookDetailPage({
    super.key,
    required this.db,
    required this.book,
    this.sourceEngine,
    this.syncManager,
  });

  final AppDatabase db;
  final Book book;
  final BookSourceEngine? sourceEngine;
  final SyncManager? syncManager;

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  late Book _book;
  List<Chapter> _chapters = const [];
  ReadingProgress? _progress;
  BookSource? _source;
  bool _loading = true;
  bool _syncingRemote = false;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _loadData();
  }

  Future<void> _loadData() async {
    final freshBook = await widget.db.getBook(_book.id) ?? _book;
    var chapters = await widget.db.getChapters(_book.id);
    final progress = await widget.db.getProgress(_book.id);

    BookSource? source;
    if (!freshBook.isLocal) {
      final allSources = await widget.db.getBookSources();
      source = allSources.where((s) => s.id == freshBook.sourceId).firstOrNull;
    }

    if (!mounted) return;
    setState(() {
      _book = freshBook;
      _chapters = chapters;
      _progress = progress;
      _source = source;
      _loading = false;
    });

    // For online books synced from cloud shelf whose intro or TOC hasn't been fetched yet, fetch automatically.
    if (!freshBook.isLocal &&
        source != null &&
        widget.sourceEngine != null &&
        freshBook.localPath.startsWith('http') &&
        (chapters.isEmpty || freshBook.intro.isEmpty)) {
      await _refreshOnlineDetail(source);
    }
  }

  Future<void> _refreshOnlineDetail(BookSource source) async {
    if (_syncingRemote || widget.sourceEngine == null) return;
    setState(() => _syncingRemote = true);
    try {
      final detail = await widget.sourceEngine!.fetchDetailAndToc(
        source,
        RemoteBookSummary(
          sourceId: source.id,
          title: _book.title,
          bookUrl: _book.localPath,
          author: _book.author,
          coverUrl: _book.coverUrl,
          intro: _book.intro,
        ),
      );
      final updatedBook = _book.copyWith(
        author: detail.book.author.isNotEmpty ? detail.book.author : _book.author,
        coverUrl: detail.book.coverUrl.isNotEmpty ? detail.book.coverUrl : _book.coverUrl,
        intro: detail.book.intro.isNotEmpty ? detail.book.intro : _book.intro,
      );
      await widget.db.upsertBook(updatedBook);
      if (detail.chapters.isNotEmpty) {
        final remapped = [
          for (final ch in detail.chapters)
            Chapter(
              id: '${_book.id}:${ch.chapterIndex}',
              bookId: _book.id,
              volumeName: ch.volumeName,
              chapterIndex: ch.chapterIndex,
              title: ch.title,
              url: ch.url,
            ),
        ];
        await widget.db.replaceChapters(_book.id, remapped);
        if (mounted) {
          setState(() {
            _book = updatedBook;
            _chapters = remapped;
          });
        }
      } else if (mounted) {
        setState(() => _book = updatedBook);
      }
    } catch (_) {
      // Non-fatal: keep local metadata visible.
    } finally {
      if (mounted) setState(() => _syncingRemote = false);
    }
  }

  Future<void> _openReader({int? chapterIndex}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ReaderPage(
          db: widget.db,
          book: _book,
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
    final aid = !_book.isLocal && _book.sourceId == 'wenku8_web'
        ? WenkuNativeService.extractAid(_book.localPath)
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
          if (!_book.isLocal && _source != null)
            IconButton(
              tooltip: '刷新目录与简介',
              onPressed: _syncingRemote ? null : () => _refreshOnlineDetail(_source!),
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
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                // Header card: cover + title + author + source badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 104,
                      height: 148,
                      child: BookCoverImage(
                        coverUrl: _book.coverUrl,
                        title: _book.title,
                        author: _book.author,
                        sourceId: _book.sourceId,
                        isLocal: _book.isLocal,
                        borderRadius: 12,
                        sourceEngine: widget.sourceEngine,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _book.title,
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (_book.author.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              _book.author,
                              style: TextStyle(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              Chip(
                                label: Text(
                                  _book.isLocal
                                      ? '本地电子书'
                                      : (_source?.name ?? _book.sourceId),
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              Chip(
                                label: Text('共 ${_chapters.length} 章'),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Progress + primary CTA
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _progress != null ? '当前进度' : '尚未开始阅读',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _progress?.chapterTitle.isNotEmpty == true
                                    ? _progress!.chapterTitle
                                    : '点击右侧按钮开始阅读',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton.icon(
                          onPressed: _chapters.isEmpty && _book.isLocal
                              ? null
                              : () => _openReader(),
                          icon: const Icon(Icons.menu_book_rounded, size: 18),
                          label: Text(_progress != null ? '继续阅读' : '开始阅读'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                // Synopsis / Intro
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '简介',
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _book.intro.trim().isNotEmpty
                              ? _book.intro.trim()
                              : (_book.isLocal
                                  ? '本地导入书籍（共 ${_chapters.length} 章，原始文件未附带简介信息）。'
                                  : (_syncingRemote ? '正在加载简介…' : '暂无简介，可点右上角刷新获取。')),
                          style: const TextStyle(height: 1.6),
                        ),
                      ],
                    ),
                  ),
                ),
                // Native Wenku8 actions (if online Wenku8 book)
                if (aid != null && _source != null && widget.sourceEngine != null) ...[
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
                              bookTitle: _book.title,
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
                              title: '${_book.title} · 举报 / 纠错',
                              url: 'https://www.wenku8.net/newmessage.php?tosys=1&title=Book%20$aid',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  '分卷目录（共 ${_chapters.length} 章）',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                if (_chapters.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _syncingRemote ? '正在加载分卷目录…' : '暂无目录，点右上角刷新或直接点击开始阅读。',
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
                                volName == currentVolume || volumeOrder.length == 1,
                            title: Text(
                              volName,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text('${byVolume[volName]!.length} 章'),
                            children: [
                              for (final ch in byVolume[volName]!)
                                ListTile(
                                  dense: true,
                                  selected: ch.chapterIndex == currentIndex &&
                                      _progress != null,
                                  title: Text(ch.title),
                                  onTap: () =>
                                      _openReader(chapterIndex: ch.chapterIndex),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
