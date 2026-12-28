import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/book_source_rule.dart';
import '../reader/reader_page.dart';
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

  Future<void> _openLoginDialog() async {
    final source = _selected;
    if (source == null) return;
    final existingCookie = await widget.engine.getCookie(source.id);
    if (!mounted) return;

    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final cookieCtrl = TextEditingController(text: existingCookie);
    var useCookieTab = false;
    var busy = false;
    String? statusMsg;

    final changed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModal) => AlertDialog(
          title: Text('${source.name} · 账号登录'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () {
                          Navigator.pop(context, false);
                          _openBrowserVerify();
                        },
                  icon: const Icon(Icons.public_rounded),
                  label: const Text('打开内置浏览器登录 / 过验证（推荐）'),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('账号密码')),
                    ButtonSegment(value: true, label: Text('粘贴 Cookie')),
                  ],
                  selected: {useCookieTab},
                  onSelectionChanged: (s) => setModal(() {
                    useCookieTab = s.first;
                    statusMsg = null;
                  }),
                ),
                const SizedBox(height: 14),
                if (!useCookieTab) ...[
                  TextField(
                    controller: userCtrl,
                    decoration: const InputDecoration(
                      labelText: '文库用户名',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: '密码',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ] else ...[
                  Text(
                    '如遇 Cloudflare 验证，可先在手机浏览器登录 www.wenku8.net 后粘贴 Cookie：',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: cookieCtrl,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'jieqiUserInfo=...; PHPSESSID=...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
                if (statusMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    statusMsg!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (_loggedIn)
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        await widget.engine.clearCookie(source.id);
                        if (context.mounted) Navigator.pop(context, true);
                      },
                child: const Text('退出登录'),
              ),
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setModal(() {
                        busy = true;
                        statusMsg = null;
                      });
                      try {
                        if (useCookieTab) {
                          await widget.engine.saveCookie(
                            source.id,
                            cookieCtrl.text,
                          );
                        } else {
                          await widget.engine.loginWithPassword(
                            source: source,
                            username: userCtrl.text,
                            password: passCtrl.text,
                          );
                        }
                        if (context.mounted) Navigator.pop(context, true);
                      } catch (e) {
                        setModal(() {
                          busy = false;
                          statusMsg = '$e'.replaceFirst('FormatException: ', '');
                        });
                      }
                    },
              child: Text(busy ? '处理中…' : (useCookieTab ? '保存 Cookie' : '登录')),
            ),
          ],
        ),
      ),
    );

    userCtrl.dispose();
    passCtrl.dispose();
    cookieCtrl.dispose();

    if (changed == true) {
      await _loadSources(autoFetch: true);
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
              onPressed: _openLoginDialog,
              icon: Icon(
                _loggedIn
                    ? Icons.verified_user_rounded
                    : Icons.account_circle_outlined,
                size: 18,
              ),
              label: Text(_loggedIn ? '已登录' : '账号登录'),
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
  const _DiscoverBookCard({required this.item, required this.onTap});

  final RemoteBookSummary item;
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
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 64,
                height: 90,
                child: item.coverUrl.isNotEmpty
                    ? Image.network(
                        item.coverUrl,
                        fit: BoxFit.cover,
                        headers: const {'Referer': 'https://www.wenku8.net/'},
                        errorBuilder: (_, _, _) => Container(
                          color: scheme.surfaceContainerHighest,
                          child: const Icon(Icons.book_rounded),
                        ),
                      )
                    : Container(
                        color: scheme.surfaceContainerHighest,
                        child: const Icon(Icons.book_rounded),
                      ),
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
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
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
