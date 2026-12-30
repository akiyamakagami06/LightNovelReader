import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/book_source_rule.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../account/account_center_page.dart';
import '../bookshelf/book_detail_page.dart';
import '../bookshelf/spine_3d_shelf.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cover_image.dart';
import '../widgets/editorial_widgets.dart';
import 'web_login_page.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    required this.db,
    required this.engine,
    this.syncManager,
    this.onShelfChanged,
  });

  final AppDatabase db;
  final BookSourceEngine engine;
  final SyncManager? syncManager;
  final VoidCallback? onShelfChanged;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final TextEditingController _queryController = TextEditingController();
  List<BookSource> _sources = const [];
  BookSource? _selected;
  Map<String, String> _feeds = const {};
  String? _selectedFeedName;
  bool _loggedIn = false;

  List<RemoteBookSummary> _results = const [];
  bool _loading = false;
  bool _isSearchMode = false;
  bool _show3DShelf = true;
  int _page = 1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSources(autoFetch: true);
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _loadSources({bool autoFetch = false}) async {
    final all = await widget.db.getBookSources();
    final enabled = all.where((s) => s.enabled).toList();
    BookSource? next = _selected;
    if (next == null || !enabled.any((s) => s.id == next!.id)) {
      next = enabled.firstOrNull;
    }

    Map<String, String> feeds = const {};
    var loggedIn = false;
    if (next != null) {
      try {
        feeds = BookSourceRule.fromJsonString(next.ruleJson).discoverFeeds;
      } catch (_) {}
      loggedIn = await widget.engine.hasCookie(next.id);
    }

    if (!mounted) return;
    setState(() {
      _sources = enabled;
      _selected = next;
      _feeds = feeds;
      _loggedIn = loggedIn;
      if (_selectedFeedName == null || !feeds.containsKey(_selectedFeedName)) {
        _selectedFeedName = feeds.keys.firstOrNull;
      }
    });

    if (autoFetch && next != null && _selectedFeedName != null) {
      await _loadFeed(_selectedFeedName!, page: 1);
    }
  }

  Future<void> _selectSource(BookSource source) async {
    Map<String, String> feeds = const {};
    try {
      feeds = BookSourceRule.fromJsonString(source.ruleJson).discoverFeeds;
    } catch (_) {}
    final loggedIn = await widget.engine.hasCookie(source.id);
    if (!mounted) return;
    setState(() {
      _selected = source;
      _feeds = feeds;
      _selectedFeedName = feeds.keys.firstOrNull;
      _loggedIn = loggedIn;
      _isSearchMode = false;
      _results = const [];
      _error = null;
    });
    if (_selectedFeedName != null) {
      await _loadFeed(_selectedFeedName!, page: 1);
    }
  }

  Future<void> _loadFeed(String feedName, {int page = 1}) async {
    final source = _selected;
    final urlTemplate = _feeds[feedName];
    if (source == null || urlTemplate == null) return;

    setState(() {
      _selectedFeedName = feedName;
      _isSearchMode = false;
      _loading = true;
      _error = null;
      _page = page;
      if (page == 1) _results = const [];
    });

    try {
      final list = await widget.engine.fetchDiscover(
        source,
        urlTemplate,
        page: page,
      );
      if (!mounted) return;
      setState(() {
        _results = page == 1 ? list : [..._results, ...list];
        if (_results.isEmpty) {
          _error = '当前榜单暂未解析到书籍，请先点击右上角「账号登录」登录后重试。';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e'.replaceFirst('FormatException: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runSearch() async {
    final source = _selected;
    final query = _queryController.text.trim();
    if (source == null || query.isEmpty) return;

    setState(() {
      _isSearchMode = true;
      _loading = true;
      _error = null;
      _results = const [];
    });

    try {
      final list = await widget.engine.search(source, query);
      if (!mounted) return;
      setState(() {
        _results = list;
        if (list.isEmpty) {
          _error = '没有搜到相关作品；轻小说文库搜索通常需要登录，可点右上角账号按钮登录。';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e'.replaceFirst('FormatException: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openBrowserVerify() async {
    final source = _selected;
    if (source == null) return;
    final rule = BookSourceRule.fromJsonString(source.ruleJson);
    final startUrl = rule.loginUrl.isNotEmpty
        ? rule.loginUrl.replaceFirst('?do=submit', '')
        : rule.baseUrl;
    final result = await Navigator.of(context).push<WebLoginResult>(
      MaterialPageRoute<WebLoginResult>(
        builder: (context) => WebLoginPage(
          title: '${source.name} · 网页验证/登录',
          initialUrl: startUrl,
        ),
      ),
    );
    if (result != null) {
      await widget.engine.saveCookie(
        source.id,
        result.cookie,
        userAgent: result.userAgent,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('浏览器会话已同步，正在刷新榜单…')),
      );
      await _loadSources(autoFetch: true);
    }
  }

  Future<void> _handleAccountAction() async {
    final source = _selected;
    if (source == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => AccountCenterPage(
          db: widget.db,
          engine: widget.engine,
          initialSourceId: source.id,
          onShelfChanged: widget.onShelfChanged,
        ),
      ),
    );
    await _loadSources(autoFetch: true);
  }

  Future<void> _openBookDetail(RemoteBookSummary summary) async {
    final source = _selected;
    if (source == null) return;
    final searchAuthor = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (context) => BookDetailPage(
          db: widget.db,
          remoteSummary: summary,
          remoteSource: source,
          sourceEngine: widget.engine,
          syncManager: widget.syncManager,
          onShelfChanged: widget.onShelfChanged,
        ),
      ),
    );
    if (searchAuthor != null && searchAuthor.trim().isNotEmpty) {
      _queryController.text = searchAuthor.trim();
      await _runSearch();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);

    Widget body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_sources.length > 1)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final src in _sources)
                        Padding(
                          padding: const EdgeInsets.only(right: 8, bottom: 8),
                          child: ChoiceChip(
                            label: Text(src.name),
                            selected: _selected?.id == src.id,
                            onSelected: (_) => _selectSource(src),
                          ),
                        ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _queryController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _runSearch(),
                      decoration: InputDecoration(
                        hintText: '搜索轻小说书名或作者…',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        filled: true,
                        fillColor: tokens.cardSurface,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(
                            color: tokens.cardBorderColor,
                          ),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide(
                            color: tokens.cardBorderColor,
                          ),
                        ),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _loading || _selected == null ? null : _runSearch,
                    child: const Text('搜索'),
                  ),
                ],
              ),
              if (_feeds.isNotEmpty) ...[
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final feedName in _feeds.keys)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(feedName),
                            selected:
                                !_isSearchMode && _selectedFeedName == feedName,
                            onSelected: (_) => _loadFeed(feedName, page: 1),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _loading && _results.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _results.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cloud_off_rounded,
                              size: 42,
                              color: scheme.primary,
                            ),
                            const SizedBox(height: 12),
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                FilledButton.icon(
                                  onPressed: _openBrowserVerify,
                                  icon: const Icon(
                                    Icons.public_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('内置浏览器验证 / 登录'),
                                ),
                                OutlinedButton(
                                  onPressed: () {
                                    if (_selectedFeedName != null) {
                                      _loadFeed(_selectedFeedName!, page: 1);
                                    }
                                  },
                                  child: const Text('重试'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )
                  : CustomScrollView(
                      slivers: [
                        if (_show3DShelf && _results.isNotEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Spine3DShelf(
                                items: [
                                  for (var i = 0; i < _results.length; i++)
                                    ShelfBookItem(
                                      book: Book(
                                        id: '${_results[i].sourceId}:${_results[i].bookUrl}',
                                        sourceId: _results[i].sourceId,
                                        title: _results[i].title,
                                        author: cleanBookAuthor(
                                          _results[i].author,
                                          _results[i].title,
                                        ),
                                        coverUrl: _results[i].coverUrl,
                                        intro: _results[i].intro,
                                        localPath: _results[i].bookUrl,
                                        inShelf: false,
                                        updatedAt: 0,
                                      ),
                                      chapterCount: 0,
                                    ),
                                ],
                                onOpen: (shelfItem) {
                                  final idx = _results.indexWhere(
                                    (r) =>
                                        '${r.sourceId}:${r.bookUrl}' ==
                                        shelfItem.book.id,
                                  );
                                  if (idx >= 0) _openBookDetail(_results[idx]);
                                },
                                onOpenDetail: (shelfItem) {
                                  final idx = _results.indexWhere(
                                    (r) =>
                                        '${r.sourceId}:${r.bookUrl}' ==
                                        shelfItem.book.id,
                                  );
                                  if (idx >= 0) _openBookDetail(_results[idx]);
                                },
                                sourceEngine: widget.engine,
                              ),
                            ),
                          ),
                        if (_show3DShelf && _results.isNotEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                18,
                                12,
                                18,
                                10,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Divider(
                                    height: 1,
                                    color: scheme.outlineVariant.withValues(
                                      alpha: 0.7,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _isSearchMode
                                        ? '搜索结果'
                                        : (_selectedFeedName ?? '榜单书目'),
                                    style: TextStyle(
                                      fontFamily: 'SourceHanSerif',
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(18, 4, 18, 112),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) {
                                if (index == _results.length) {
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Center(
                                      child: TextButton(
                                        onPressed: _loading ||
                                                _selectedFeedName == null
                                            ? null
                                            : () => _loadFeed(
                                                  _selectedFeedName!,
                                                  page: _page + 1,
                                                ),
                                        child: Text(
                                          _loading ? '加载中…' : '加载下一页',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                final item = _results[index];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _DiscoverBookCard(
                                    item: item,
                                    rankIndex:
                                        _isSearchMode ? null : index + 1,
                                    engine: widget.engine,
                                    onTap: () => _openBookDetail(item),
                                  ),
                                );
                              },
                              childCount: _results.length +
                                  (!_isSearchMode && _results.isNotEmpty
                                      ? 1
                                      : 0),
                            ),
                          ),
                        ),
                      ],
                    ),
        ),
      ],
    );

    if (tokens.visualStyle != AppVisualStyle.minimal) {
      body = EditorialGridBackground(child: body);
    }

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              '发现',
              style: TextStyle(
                fontFamily: 'SourceHanSerif',
                fontSize: 25,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _show3DShelf ? '切换纯列表视图' : '开启立体书架展示',
            onPressed: () => setState(() => _show3DShelf = !_show3DShelf),
            icon: Icon(
              _show3DShelf
                  ? Icons.view_agenda_outlined
                  : Icons.view_carousel_outlined,
            ),
          ),
          if (_selected != null)
            TextButton.icon(
              onPressed: _handleAccountAction,
              icon: Icon(
                _loggedIn
                    ? Icons.verified_user_rounded
                    : Icons.account_circle_outlined,
                size: 18,
              ),
              label: Text(_loggedIn ? '已登录' : '网页登录'),
            ),
          IconButton(
            tooltip: '刷新',
            onPressed: () {
              if (_selectedFeedName != null && !_isSearchMode) {
                _loadFeed(_selectedFeedName!, page: 1);
              } else {
                _loadSources(autoFetch: true);
              }
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: body,
    );
  }
}

class _DiscoverBookCard extends StatelessWidget {
  const _DiscoverBookCard({
    required this.item,
    required this.engine,
    required this.onTap,
    this.rankIndex,
  });

  final RemoteBookSummary item;
  final BookSourceEngine engine;
  final VoidCallback onTap;
  final int? rankIndex;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);

    return InkWell(
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: tokens.showCardBorder
              ? Border.all(color: tokens.cardBorderColor)
              : null,
          boxShadow: [
            BoxShadow(
              color: tokens.cardShadowColor,
              blurRadius: tokens.cardShadowBlur * 0.6,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 62,
              height: 88,
              child: GalleryBookCover(
                coverUrl: item.coverUrl,
                title: item.title,
                author: item.author,
                sourceId: item.sourceId,
                compact: true,
                showJacketFrame: false,
                sourceEngine: engine,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (rankIndex != null) ...[
                        Text(
                          rankIndex.toString().padLeft(2, '0'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: rankIndex! <= 3
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (cleanBookAuthor(item.author, item.title).isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      cleanBookAuthor(item.author, item.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                  if (item.intro.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      item.intro,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
