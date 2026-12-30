import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/book_source_rule.dart';
import '../reader/reader_page.dart';
import '../widgets/book_cover_image.dart';
import 'web_action_page.dart';
import 'web_login_page.dart';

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
  Map<String, String> _feeds = const {};
  String? _selectedFeedName;
  bool _loggedIn = false;

  List<RemoteBookSummary> _results = const [];
  bool _loading = false;
  bool _isSearchMode = false;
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

  IconData _iconForAction(String iconKey) => switch (iconKey) {
    'checkin' => Icons.event_available_rounded,
    'review' => Icons.forum_outlined,
    'vote' => Icons.thumb_up_alt_outlined,
    'shelf' => Icons.bookmarks_outlined,
    'report' => Icons.flag_outlined,
    _ => Icons.open_in_browser_rounded,
  };

  Future<void> _openWebAction(String title, String url) async {
    if (url.trim().isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => WebActionPage(title: title, url: url),
      ),
    );
  }

  Future<void> _handleAccountAction() async {
    final source = _selected;
    if (source == null) return;
    if (!_loggedIn) {
      await _openBrowserVerify();
      return;
    }
    BookSourceRule? rule;
    try {
      rule = BookSourceRule.fromJsonString(source.ruleJson);
    } catch (_) {}

    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rule != null && rule.shelfUrl.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.cloud_download_outlined),
                title: Text('同步 ${source.name} 云书架'),
                subtitle: const Text('把官网收藏的书全部拉进本软件书架'),
                onTap: () => Navigator.pop(context, 'sync_shelf'),
              ),
            if (rule != null)
              for (var i = 0; i < rule.accountActions.length; i++)
                ListTile(
                  leading: Icon(_iconForAction(rule.accountActions[i].icon)),
                  title: Text(rule.accountActions[i].label),
                  subtitle: Text('${source.name} 专属功能（共享本地登录态）'),
                  onTap: () => Navigator.pop(context, 'action:$i'),
                ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.public_rounded),
              title: const Text('重新打开内置网页验证 / 登录'),
              subtitle: const Text('遇到验证码或会话过期时使用，会话仅存手机本地'),
              onTap: () => Navigator.pop(context, 'reverify'),
            ),
            ListTile(
              leading: const Icon(Icons.logout_rounded),
              title: const Text('退出登录（清除本地会话）'),
              onTap: () => Navigator.pop(context, 'logout'),
            ),
          ],
        ),
      ),
    );
    if (action == 'sync_shelf') {
      try {
        final count = await widget.engine.syncRemoteShelf(source);
        widget.onShelfChanged?.call();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已同步云书架：共 $count 本书')),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '同步失败：${'$e'.replaceFirst('FormatException: ', '')}',
            ),
          ),
        );
      }
    } else if (action != null && action.startsWith('action:') && rule != null) {
      final idx = int.tryParse(action.substring('action:'.length));
      if (idx != null && idx >= 0 && idx < rule.accountActions.length) {
        final item = rule.accountActions[idx];
        await _openWebAction('${source.name} · ${item.label}', item.url);
      }
    } else if (action == 'reverify') {
      await _openBrowserVerify();
    } else if (action == 'logout') {
      await widget.engine.clearCookie(source.id);
      await _loadSources(autoFetch: true);
    }
  }

  Future<void> _openBookDetail(RemoteBookSummary summary) async {
    final source = _selected;
    if (source == null) return;
    final searchAuthor = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (context) => _RemoteBookDetailPage(
          db: widget.db,
          engine: widget.engine,
          source: source,
          summary: summary,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '发现',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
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
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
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
                          fillColor: isDark
                              ? scheme.surfaceContainerLow
                              : const Color(0xFFFFFDFA),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: scheme.outlineVariant,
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
                                    icon: const Icon(Icons.public_rounded, size: 18),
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
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                        itemCount:
                            _results.length + (!_isSearchMode && _results.isNotEmpty ? 1 : 0),
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          if (index == _results.length) {
                            return Center(
                              child: TextButton(
                                onPressed: _loading || _selectedFeedName == null
                                    ? null
                                    : () => _loadFeed(
                                          _selectedFeedName!,
                                          page: _page + 1,
                                        ),
                                child: Text(_loading ? '加载中…' : '加载下一页'),
                              ),
                            );
                          }
                          final item = _results[index];
                          return _DiscoverBookCard(
                            item: item,
                            engine: widget.engine,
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

class _DiscoverBookCard extends StatelessWidget {
  const _DiscoverBookCard({
    required this.item,
    required this.engine,
    required this.onTap,
  });

  final RemoteBookSummary item;
  final BookSourceEngine engine;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? scheme.surfaceContainerLow : const Color(0xFFFFFDFA),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark
                ? scheme.outlineVariant.withValues(alpha: 0.4)
                : const Color(0xFFE8E1D3),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 64,
              height: 90,
              child: BookCoverImage(
                coverUrl: item.coverUrl,
                title: item.title,
                author: item.author,
                sourceId: item.sourceId,
                compact: true,
                borderRadius: 10,
                sourceEngine: engine,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (item.author.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: scheme.primary),
                    ),
                  ],
                  if (item.intro.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.intro,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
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
        _error = '加载详情失败：$e'.replaceFirst('FormatException: ', '');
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

  List<Widget> _buildSourceBookActions(BuildContext context) {
    List<SourceAction> actions = const [];
    try {
      actions = BookSourceRule.fromJsonString(widget.source.ruleJson).bookActions;
    } catch (_) {}
    if (actions.isEmpty) return const [];

    IconData iconFor(String key) => switch (key) {
      'review' => Icons.forum_outlined,
      'vote' => Icons.thumb_up_alt_outlined,
      'shelf' => Icons.bookmark_add_outlined,
      'report' => Icons.flag_outlined,
      _ => Icons.open_in_browser_rounded,
    };

    return [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final act in actions)
            ActionChip(
              avatar: Icon(iconFor(act.icon), size: 16),
              label: Text(act.label),
              onPressed: () {
                final targetUrl = act.resolveUrl(
                  bookUrl: widget.summary.bookUrl,
                );
                if (targetUrl.isEmpty) return;
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => WebActionPage(
                      title: '${widget.summary.title} · ${act.label}',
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.summary.title)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _error = null;
                            });
                            _loadDetail();
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('重试加载'),
                        ),
                      ],
                    ),
                  ),
                )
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
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (_detail!.book.author.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                final clean = _detail!.book.author
                                    .replaceFirst(RegExp(r'^作者[:：]\s*'), '')
                                    .trim();
                                if (clean.isNotEmpty) {
                                  Navigator.of(context).pop(clean);
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _detail!.book.author,
                                      style: TextStyle(
                                        color: Theme.of(context).colorScheme.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.search_rounded,
                                      size: 14,
                                      color: Theme.of(context).colorScheme.primary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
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
                          ..._buildSourceBookActions(context),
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
