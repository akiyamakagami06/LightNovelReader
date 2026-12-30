import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/sync/webdav_sync_service.dart';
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

  List<Chapter> _chapters = const [];
  int _currentIndex = 0;
  String _content = '';
  bool _loading = true;
  bool _showHud = false;
  ReaderSettings _settings = const ReaderSettings();

  @override
  void initState() {
    super.initState();
    _initReader();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initReader() async {
    final settings = await ReaderSettings.load(widget.db);
    var chapters = await widget.db.getChapters(widget.book.id);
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

    if (!mounted) return;
    setState(() {
      _settings = settings;
      _chapters = chapters;
      _currentIndex = startIdx;
    });

    if (chapters.isNotEmpty) {
      await _loadChapter(startIdx);
    } else if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadChapter(int index) async {
    if (index < 0 || index >= _chapters.length) return;
    setState(() {
      _loading = true;
      _currentIndex = index;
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

    await _saveProgress(index, chapter.title);

    if (!mounted) return;
    setState(() {
      _content = text;
      _loading = false;
    });

    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _saveProgress(int chapterIndex, String chapterTitle) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await widget.db.upsertProgress(
      ReadingProgress(
        bookId: widget.book.id,
        chapterIndex: chapterIndex,
        charOffset: 0,
        chapterTitle: chapterTitle,
        updatedAt: now,
      ),
    );
    if (widget.syncManager != null) {
      unawaited(widget.syncManager!.syncSilentlyIfEnabled());
    }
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已添加书签：${chapter.title}')),
    );
  }

  Future<void> _updateSettings(ReaderSettings next) async {
    setState(() => _settings = next);
    await next.save(widget.db);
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

  void _openIllustrationLightbox(File imageFile) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: const Text('插图灯箱'),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 5.0,
              child: Image.file(imageFile),
            ),
          ),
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
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                '目录（共 ${_chapters.length} 章）',
                style: Theme.of(context).textTheme.titleMedium,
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
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('排版与配色', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
              Row(
                children: [
                  const SizedBox(width: 56, child: Text('字号')),
                  Expanded(
                    child: Slider(
                      min: 14,
                      max: 28,
                      divisions: 14,
                      value: _settings.fontSize,
                      label: _settings.fontSize.toStringAsFixed(0),
                      onChanged: (v) {
                        setModalState(() {});
                        _updateSettings(_settings.copyWith(fontSize: v));
                      },
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: Text(_settings.fontSize.toStringAsFixed(0)),
                  ),
                ],
              ),
              Row(
                children: [
                  const SizedBox(width: 56, child: Text('行距')),
                  Expanded(
                    child: Slider(
                      min: 1.4,
                      max: 2.2,
                      divisions: 8,
                      value: _settings.lineHeight,
                      label: _settings.lineHeight.toStringAsFixed(1),
                      onChanged: (v) {
                        setModalState(() {});
                        _updateSettings(_settings.copyWith(lineHeight: v));
                      },
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: Text(_settings.lineHeight.toStringAsFixed(1)),
                  ),
                ],
              ),
              Row(
                children: [
                  const SizedBox(width: 56, child: Text('边距')),
                  Expanded(
                    child: Slider(
                      min: 12,
                      max: 36,
                      divisions: 6,
                      value: _settings.horizontalPadding,
                      label: _settings.horizontalPadding.toStringAsFixed(0),
                      onChanged: (v) {
                        setModalState(() {});
                        _updateSettings(_settings.copyWith(horizontalPadding: v));
                      },
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: Text(_settings.horizontalPadding.toStringAsFixed(0)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = _settings.theme;
    final chapter = _chapters.isNotEmpty ? _chapters[_currentIndex] : null;
    final paragraphs = _content
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        children: [
          SafeArea(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => setState(() => _showHud = !_showHud),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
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
                            chapter.volumeName,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.secondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            chapter.title,
                            style: TextStyle(
                              fontSize: _settings.fontSize + 4,
                              fontWeight: FontWeight.w700,
                              color: palette.text,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                        for (final block in paragraphs)
                          _buildContentBlock(block, palette),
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
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.secondary,
                              ),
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
            ),
          ),
          if (_showHud) _buildTopBar(chapter),
          if (_showHud) _buildBottomBar(),
        ],
      ),
    );
  }

  void _openIllustrationLightboxBytes(Uint8List bytes) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: const Text('插图灯箱'),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 5.0,
              child: Image.memory(bytes),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContentBlock(String block, ReaderThemePreset palette) {
    final imgMatch = RegExp(r'^\[IMG:(.+)\]$').firstMatch(block);
    if (imgMatch != null) {
      final token = imgMatch.group(1)!;
      if ((token.startsWith('http://') || token.startsWith('https://')) &&
          widget.sourceEngine != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: FutureBuilder<Uint8List?>(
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
                onTap: () => _openIllustrationLightboxBytes(bytes),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              );
            },
          ),
        );
      }
      final file = _resolveIllustrationFile(token);
      if (file != null) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: GestureDetector(
            onTap: () => _openIllustrationLightbox(file),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(file, fit: BoxFit.contain),
            ),
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          '[插图未缓存：$token]',
          style: TextStyle(fontSize: 12, color: palette.secondary),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        block,
        style: TextStyle(
          fontSize: _settings.fontSize,
          height: _settings.lineHeight,
          color: palette.text,
        ),
      ),
    );
  }

  Widget _buildTopBar(Chapter? chapter) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Material(
        elevation: 2,
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              IconButton(
                tooltip: '返回书架',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.pop(context),
              ),
              Expanded(
                child: Text(
                  chapter?.title ?? widget.book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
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
      ),
    );
  }

  Widget _buildBottomBar() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Material(
        elevation: 4,
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
          ),
        ),
      ),
    );
  }
}
