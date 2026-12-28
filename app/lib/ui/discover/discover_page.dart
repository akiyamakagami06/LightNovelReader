import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../reader/reader_page.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    required this.db,
    required this.engine,
    this.onShelfChanged,
  });

  final AppDatabase db;
  final BookSourceEngine engine;
  final VoidCallback? onShelfChanged;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final TextEditingController _queryController = TextEditingController();
  List<BookSource> _sources = const [];
  BookSource? _selected;
  List<RemoteBookSummary> _results = const [];
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSources();
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _loadSources() async {
    final all = await widget.db.getBookSources();
    final enabled = all.where((s) => s.enabled).toList();
    if (!mounted) return;
    setState(() {
      _sources = enabled;
      if (_selected == null || !enabled.any((s) => s.id == _selected!.id)) {
        _selected = enabled.firstOrNull;
      }
    });
  }

  Future<void> _runSearch() async {
    final source = _selected;
    final query = _queryController.text.trim();
    if (source == null || query.isEmpty) return;

    setState(() {
      _searching = true;
      _error = null;
      _results = const [];
    });

    try {
      final list = await widget.engine.search(source, query);
      if (!mounted) return;
      setState(() {
        _results = list;
        if (list.isEmpty) _error = '没有搜到相关作品，可尝试换个关键词或检查书源规则。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '搜索失败：$e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _openBookDetail(RemoteBookSummary summary) async {
    final source = _selected;
    if (source == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => _RemoteBookDetailPage(
          db: widget.db,
          engine: widget.engine,
          source: source,
          summary: summary,
          onShelfChanged: widget.onShelfChanged,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('发现与搜书'),
        actions: [
          IconButton(
            tooltip: '刷新书源列表',
            onPressed: _loadSources,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_sources.isNotEmpty)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final src in _sources)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(src.name),
                              selected: _selected?.id == src.id,
                              onSelected: (_) => setState(() => _selected = src),
                            ),
                          ),
                      ],
                    ),
                  )
                else
                  const Text('暂无已启用的书源，请先到「书源」页启用或导入。'),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _queryController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _runSearch(),
                        decoration: const InputDecoration(
                          hintText: '输入书名或作者搜索…',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _searching || _selected == null ? null : _runSearch,
                      child: const Text('搜索'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _searching
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_error!, textAlign: TextAlign.center),
                        ),
                      )
                    : _results.isEmpty
                        ? const Center(child: Text('输入书名后点击搜索开始找书'))
                        : ListView.separated(
                            itemCount: _results.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final item = _results[index];
                              return ListTile(
                                title: Text(item.title),
                                subtitle: Text(
                                  [
                                    if (item.author.isNotEmpty) item.author,
                                    if (item.intro.isNotEmpty) item.intro,
                                  ].join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () => _openBookDetail(item),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class _RemoteBookDetailPage extends StatefulWidget {
  const _RemoteBookDetailPage({
    required this.db,
    required this.engine,
    required this.source,
    required this.summary,
    this.onShelfChanged,
  });

  final AppDatabase db;
  final BookSourceEngine engine;
  final BookSource source;
  final RemoteBookSummary summary;
  final VoidCallback? onShelfChanged;

  @override
  State<_RemoteBookDetailPage> createState() => _RemoteBookDetailPageState();
}

class _RemoteBookDetailPageState extends State<_RemoteBookDetailPage> {
  RemoteBookDetail? _detail;
  bool _loading = true;
  bool _inShelf = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    try {
      final detail = await widget.engine.fetchDetailAndToc(
        widget.source,
        widget.summary,
      );
      final existing = await widget.db.getBook(detail.book.id);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _inShelf = existing?.inShelf == true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '加载详情失败：$e';
        _loading = false;
      });
    }
  }

  Future<void> _addToShelf() async {
    final detail = _detail;
    if (detail == null) return;
    await widget.db.upsertBook(detail.book);
    await widget.db.replaceChapters(detail.book.id, detail.chapters);
    widget.onShelfChanged?.call();
    if (!mounted) return;
    setState(() => _inShelf = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已加入书架：《${detail.book.title}》')),
    );
  }

  Future<void> _startReading({int chapterIndex = 0}) async {
    final detail = _detail;
    if (detail == null) return;
    if (!_inShelf) {
      await _addToShelf();
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ReaderPage(
          db: widget.db,
          book: detail.book,
          initialChapterIndex: chapterIndex,
          sourceEngine: widget.engine,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.summary.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _detail!.book.title,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          if (_detail!.book.author.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(_detail!.book.author),
                          ],
                          if (_detail!.book.intro.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              _detail!.book.intro,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: _inShelf ? null : _addToShelf,
                                icon: Icon(_inShelf ? Icons.check_rounded : Icons.add_rounded),
                                label: Text(_inShelf ? '已在书架' : '加入书架'),
                              ),
                              const SizedBox(width: 12),
                              FilledButton.icon(
                                onPressed: _detail!.chapters.isEmpty
                                    ? null
                                    : () => _startReading(),
                                icon: const Icon(Icons.menu_book_rounded),
                                label: const Text('立即阅读'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Text('目录（共 ${_detail!.chapters.length} 章）'),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: _detail!.chapters.length,
                        itemBuilder: (context, index) {
                          final ch = _detail!.chapters[index];
                          return ListTile(
                            dense: true,
                            title: Text(ch.title),
                            subtitle: Text(ch.volumeName),
                            onTap: () => _startReading(chapterIndex: index),
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}
