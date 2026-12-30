import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/cache/cache_manager.dart';
import '../../data/models.dart';

class BookSearchMatch {
  const BookSearchMatch({
    required this.chapter,
    required this.snippet,
    required this.matchedTitle,
  });

  final Chapter chapter;
  final String snippet;
  final bool matchedTitle;
}

/// Pure helper that searches across a book's chapter titles and any locally
/// available or cached chapter text.
class BookInTextSearcher {
  static Future<({List<BookSearchMatch> matches, int fullTextCount})> search({
    required List<Chapter> chapters,
    required String query,
    CacheManager? cacheManager,
    int maxMatches = 120,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return (matches: const <BookSearchMatch>[], fullTextCount: 0);
    }
    final lowerQuery = trimmed.toLowerCase();
    final matches = <BookSearchMatch>[];
    var fullTextCount = 0;

    for (final ch in chapters) {
      final titleHit = ch.title.toLowerCase().contains(lowerQuery);
      String? body;
      if (ch.cachedPath.isNotEmpty) {
        final f = File(ch.cachedPath);
        if (await f.exists()) {
          body = await f.readAsString();
        }
      }
      if (body == null && cacheManager != null && ch.url.isNotEmpty) {
        final bytes = await cacheManager.getBytes(
          'chapter:${ch.id}:${ch.url}',
          extension: '.txt',
        );
        if (bytes != null) {
          body = utf8.decode(bytes, allowMalformed: true);
        }
      }

      if (body != null && body.isNotEmpty) {
        fullTextCount++;
        final lowerBody = body.toLowerCase();
        var start = 0;
        var chapterHits = 0;
        while (chapterHits < 3 && matches.length < maxMatches) {
          final idx = lowerBody.indexOf(lowerQuery, start);
          if (idx < 0) break;
          final snipStart = (idx - 24).clamp(0, body.length);
          final snipEnd = (idx + trimmed.length + 36).clamp(0, body.length);
          final rawSnippet = body
              .substring(snipStart, snipEnd)
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final snippet =
              '${snipStart > 0 ? '…' : ''}$rawSnippet${snipEnd < body.length ? '…' : ''}';
          matches.add(
            BookSearchMatch(
              chapter: ch,
              snippet: snippet,
              matchedTitle: false,
            ),
          );
          chapterHits++;
          start = idx + trimmed.length;
        }
        if (chapterHits == 0 && titleHit && matches.length < maxMatches) {
          matches.add(
            BookSearchMatch(
              chapter: ch,
              snippet: '章节标题匹配：${ch.title}',
              matchedTitle: true,
            ),
          );
        }
      } else if (titleHit && matches.length < maxMatches) {
        matches.add(
          BookSearchMatch(
            chapter: ch,
            snippet: '章节标题匹配（正文尚未缓存）',
            matchedTitle: true,
          ),
        );
      }
    }

    return (matches: matches, fullTextCount: fullTextCount);
  }
}

/// In-book keyword search screen. Pops with the tapped `chapterIndex` (`int`).
class BookSearchPage extends StatefulWidget {
  const BookSearchPage({
    super.key,
    required this.book,
    required this.chapters,
    this.cacheManager,
  });

  final Book book;
  final List<Chapter> chapters;
  final CacheManager? cacheManager;

  @override
  State<BookSearchPage> createState() => _BookSearchPageState();
}

class _BookSearchPageState extends State<BookSearchPage> {
  final TextEditingController _controller = TextEditingController();
  List<BookSearchMatch> _matches = const [];
  int _fullTextCount = 0;
  bool _searching = false;
  bool _hasSearched = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _hasSearched = true;
    });
    final result = await BookInTextSearcher.search(
      chapters: widget.chapters,
      query: q,
      cacheManager: widget.cacheManager,
    );
    if (!mounted) return;
    setState(() {
      _matches = result.matches;
      _fullTextCount = result.fullTextCount;
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.chapters.length;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '在《${widget.book.title}》中搜角色名或关键词…',
            border: InputBorder.none,
          ),
          onSubmitted: (_) => _runSearch(),
        ),
        actions: [
          IconButton(
            tooltip: '搜索',
            icon: const Icon(Icons.search_rounded),
            onPressed: _runSearch,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hasSearched && !_searching)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Text(
                '找到 ${_matches.length} 处匹配 · 已检索 $_fullTextCount / $total 章正文'
                '${_fullTextCount < total && !widget.book.isLocal ? '（未缓存章节仅搜标题，可先按卷缓存）' : ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: _searching
                ? const Center(child: CircularProgressIndicator())
                : !_hasSearched
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            '输入人物名、招式或台词片段即可搜索。\n本地书与已缓存章节支持全文检索。',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : _matches.isEmpty
                        ? const Center(child: Text('没有找到相关内容'))
                        : ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: _matches.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, idx) {
                              final m = _matches[idx];
                              return Card(
                                child: ListTile(
                                  title: Text(
                                    '${m.chapter.volumeName} · ${m.chapter.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      m.snippet,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  trailing: const Icon(Icons.chevron_right_rounded),
                                  onTap: () => Navigator.of(context).pop(
                                    m.chapter.chapterIndex,
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
