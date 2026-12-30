import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/local/local_book_importer.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../reader/reader_page.dart';
import '../settings/haptics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cover_image.dart';
import '../widgets/editorial_widgets.dart';
import 'book_detail_page.dart';
import 'film_strip_shelf.dart';
import 'spine_3d_shelf.dart';
import 'vinyl_exlibris_shelf.dart';

enum ShelfViewMode {
  spine3d(
    id: 'spine3d',
    label: '立体书架',
    subtitle: '纤薄回环立体书脊 · 下滑浏览全部书籍',
    icon: Icons.view_carousel_outlined,
  ),
  filmStrip(
    id: 'filmStrip',
    label: '一卷胶片',
    subtitle: '35mm 实体胶片过片展台 · 下滑浏览全部书籍',
    icon: Icons.movie_filter_outlined,
  ),
  vinylExLibris(
    id: 'vinylExLibris',
    label: '黑胶书票',
    subtitle: '独家收藏模式 · 黑胶唱片封套 + 藏书票',
    icon: Icons.album_outlined,
  ),
  list(
    id: 'list',
    label: '图书列表',
    subtitle: '极简清爽档案列表 · 直达全部书籍',
    icon: Icons.view_agenda_outlined,
  );

  const ShelfViewMode({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
  });

  final String id;
  final String label;
  final String subtitle;
  final IconData icon;

  static ShelfViewMode fromId(String? id) {
    if (id == 'grid') return filmStrip;
    return values.firstWhere((e) => e.id == id, orElse: () => spine3d);
  }
}

class BookshelfPage extends StatefulWidget {
  const BookshelfPage({
    super.key,
    required this.db,
    required this.importer,
    this.sourceEngine,
    this.syncManager,
  });

  final AppDatabase db;
  final LocalBookImporter importer;
  final BookSourceEngine? sourceEngine;
  final SyncManager? syncManager;

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  static const String _viewModeSettingKey = 'shelf.view_mode';

  List<ShelfBookItem> _items = const [];
  Map<String, String> _sourceNames = const {};
  String _sourceFilter = 'all';
  bool _loading = true;
  bool _importing = false;
  bool _syncingCloudShelf = false;
  ShelfViewMode _viewMode = ShelfViewMode.spine3d;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final items = await widget.db.getShelfItems();
    final sources = await widget.db.getBookSources();
    final savedMode = await widget.db.getSetting(_viewModeSettingKey);
    final names = <String, String>{
      'local': '本地',
      for (final s in sources) s.id: s.name,
    };
    if (!mounted) return;
    setState(() {
      _items = items;
      _sourceNames = names;
      if (savedMode != null) {
        _viewMode = ShelfViewMode.fromId(savedMode);
      }
      if (_sourceFilter != 'all' &&
          !items.any((i) => i.book.sourceId == _sourceFilter)) {
        _sourceFilter = 'all';
      }
      _loading = false;
    });
  }

  Future<void> _setViewMode(ShelfViewMode mode) async {
    AppHaptics.button();
    setState(() => _viewMode = mode);
    await widget.db.setSetting(_viewModeSettingKey, mode.id);
  }

  Future<void> _showViewModeSheet() async {
    AppHaptics.button();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final cs = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '选择书架陈列模式',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                for (final mode in ShelfViewMode.values)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    selected: _viewMode == mode,
                    selectedTileColor: cs.primary.withValues(alpha: 0.10),
                    leading: Icon(mode.icon),
                    title: Text(
                      mode.label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      mode.subtitle,
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: _viewMode == mode
                        ? Icon(Icons.check_circle_rounded, color: cs.primary)
                        : null,
                    onTap: () {
                      Navigator.pop(context);
                      _setViewMode(mode);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showSourceFilterSheet() async {
    final sourceIds = <String>{
      for (final item in _items) item.book.sourceId,
    }.toList();
    AppHaptics.button();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final cs = Theme.of(context).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '按来源筛选书架',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  selected: _sourceFilter == 'all',
                  selectedTileColor: cs.primary.withValues(alpha: 0.10),
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('全部书籍'),
                  trailing: Text('${_items.length} 本'),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() => _sourceFilter = 'all');
                  },
                ),
                for (final id in sourceIds)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: _sourceFilter == id,
                    selectedTileColor: cs.primary.withValues(alpha: 0.10),
                    leading: Icon(
                      id == 'local'
                          ? Icons.book_outlined
                          : Icons.cloud_outlined,
                    ),
                    title: Text(_sourceNames[id] ?? id),
                    trailing: Text(
                      '${_items.where((i) => i.book.sourceId == id).length} 本',
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      setState(() => _sourceFilter = id);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handlePullRefresh() async {
    final autoRefresh = await widget.db.getSetting('shelf.autoSyncCloudOnRefresh');
    final shouldSyncCloud = autoRefresh == null || autoRefresh == 'true';
    if (shouldSyncCloud && widget.sourceEngine != null) {
      try {
        if (await widget.sourceEngine!.hasCookie('wenku8_web')) {
          final sources = await widget.db.getBookSources();
          final wenku = sources.where((s) => s.id == 'wenku8_web').firstOrNull;
          if (wenku != null) {
            await widget.sourceEngine!.syncRemoteShelf(wenku);
          }
        }
      } catch (_) {}
    }
    await _reload();
  }

  Future<void> _importLocalFile() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['txt', 'epub'],
      );
      if (picked.isEmpty) return;
      final file = picked.first;
      final bytes = await file.readAsBytes();
      final book = await widget.importer.importBytes(
        fileName: file.name,
        bytes: bytes,
      );
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导入《${book.title}》')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _confirmDelete(ShelfBookItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('移出书架'),
        content: Text('确定要删除《${item.book.title}》以及它的本地缓存文件吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.importer.removeBookAndFiles(item.book);
      await _reload();
    }
  }

  Future<void> _syncWenkuCloudShelf() async {
    final engine = widget.sourceEngine;
    if (engine == null || _syncingCloudShelf) return;
    setState(() => _syncingCloudShelf = true);
    try {
      final sources = await widget.db.getBookSources();
      final wenku = sources.where((s) => s.id == 'wenku8_web').firstOrNull ??
          sources.where((s) => s.enabled).firstOrNull;
      if (wenku == null) {
        throw const FormatException('请先在「书源」页启用轻小说文库书源');
      }
      final count = await engine.syncRemoteShelf(wenku);
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? '已同步文库云书架：共 $count 本轻小说'
                : '未在文库云书架中发现收藏书籍（请确认已在「发现」页完成网页登录）',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '同步云书架失败：${'$e'.replaceFirst('FormatException: ', '')}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _syncingCloudShelf = false);
    }
  }

  Future<void> _openBookDetail(ShelfBookItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => BookDetailPage(
          db: widget.db,
          book: item.book,
          sourceEngine: widget.sourceEngine,
          syncManager: widget.syncManager,
        ),
      ),
    );
    await _reload();
  }

  Future<void> _openBook(ShelfBookItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ReaderPage(
          db: widget.db,
          book: item.book,
          sourceEngine: widget.sourceEngine,
          syncManager: widget.syncManager,
        ),
      ),
    );
    await _reload();
  }

  List<ShelfBookItem> get _filteredItems => _sourceFilter == 'all'
      ? _items
      : _items.where((i) => i.book.sourceId == _sourceFilter).toList();

  Widget _buildEditorialHeader(BuildContext context, List<ShelfBookItem> visible) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    final filterLabel = _sourceFilter == 'all'
        ? '全部书籍'
        : (_sourceNames[_sourceFilter] ?? _sourceFilter);

    return Container(
      decoration: BoxDecoration(
        gradient: tokens.visualStyle == AppVisualStyle.ambient
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tokens.heroGlowStart, tokens.heroGlowMid],
              )
            : null,
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: 书架 / 02 / PERSONAL ARCHIVE + circular action buttons
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '书架',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '02 / PERSONAL ARCHIVE',
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              if (widget.sourceEngine != null) ...[
                _CircleIconButton(
                  tooltip: '同步文库云书架',
                  onTap: _syncingCloudShelf ? null : _syncWenkuCloudShelf,
                  child: _syncingCloudShelf
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.cloud_download_outlined, size: 20),
                ),
                const SizedBox(width: 10),
              ],
              _CircleIconButton(
                tooltip: '导入本地 TXT / EPUB',
                onTap: _importing ? null : _importLocalFile,
                child: _importing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_rounded, size: 22),
              ),
            ],
          ),
          if (_items.isNotEmpty) ...[
            const SizedBox(height: 16),
            // COLLECTION / REGION ———————— ▪ + Mode title
            Row(
              children: [
                Text(
                  'COLLECTION / REGION',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.6,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    height: 0.8,
                    color: cs.outlineVariant.withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurface.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _viewMode.label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            // Filter capsule + count + mode switcher button
            Row(
              children: [
                Material(
                  color: tokens.cardSurface.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _showSourceFilterSheet,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: tokens.cardBorderColor.withValues(alpha: 0.75),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.folder_outlined,
                            size: 16,
                            color: cs.onSurface,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            filterLabel,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '${visible.length} 本',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                _CircleIconButton(
                  tooltip: '切换书架陈列模式（立体书架 / 黑胶书票 / 画廊 / 列表）',
                  onTap: _showViewModeSheet,
                  child: Icon(_viewMode.icon, size: 19),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _filteredItems;
    final tokens = AppThemeTokens.of(context);

    Widget content = SafeArea(
      bottom: false,
      child: Column(
        children: [
          _buildEditorialHeader(context, visibleItems),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? _EmptyShelfView(onImport: _importLocalFile)
                    : RefreshIndicator(
                        onRefresh: _handlePullRefresh,
                        child: visibleItems.isEmpty
                            ? const Center(child: Text('该分类下暂无书籍'))
                            : switch (_viewMode) {
                                ShelfViewMode.spine3d =>
                                  _buildStageWithAllBooks(
                                    items: visibleItems,
                                    stage: Spine3DShelf(
                                      items: visibleItems,
                                      onOpen: _openBook,
                                      onOpenDetail: _openBookDetail,
                                      onDelete: _confirmDelete,
                                      sourceEngine: widget.sourceEngine,
                                    ),
                                  ),
                                ShelfViewMode.filmStrip =>
                                  _buildStageWithAllBooks(
                                    items: visibleItems,
                                    stage: FilmStripShelf(
                                      items: visibleItems,
                                      onOpen: _openBook,
                                      onOpenDetail: _openBookDetail,
                                      onDelete: _confirmDelete,
                                      sourceEngine: widget.sourceEngine,
                                    ),
                                  ),
                                ShelfViewMode.vinylExLibris =>
                                  _buildStageWithAllBooks(
                                    items: visibleItems,
                                    stage: VinylExLibrisShelf(
                                      items: visibleItems,
                                      onOpen: _openBook,
                                      onOpenDetail: _openBookDetail,
                                      onDelete: _confirmDelete,
                                      sourceEngine: widget.sourceEngine,
                                    ),
                                  ),
                                ShelfViewMode.list =>
                                  _buildPureBookList(visibleItems),
                              },
                      ),
          ),
        ],
      ),
    );

    if (tokens.visualStyle != AppVisualStyle.minimal) {
      content = EditorialGridBackground(child: content);
    }

    return Scaffold(body: content);
  }

  /// Unified two-tier layout matching the reference design:
  /// Top visual showcase stage (Spine 3D / Art Gallery / Vinyl Ex Libris)
  /// seamlessly followed below by the clean archival "全部书籍" list.
  Widget _buildStageWithAllBooks({
    required List<ShelfBookItem> items,
    required Widget stage,
  }) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: stage),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 26, 20, 10),
            child: EditorialSectionHeader(
              index: '02',
              englishLabel: 'ALL BOOKS',
              title: '全部书籍',
            ),
          ),
        ),
        _buildEditorialBookSliverList(items),
        const SliverToBoxAdapter(child: SizedBox(height: 112)),
      ],
    );
  }

  Widget _buildPureBookList(List<ShelfBookItem> items) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 6)),
        _buildEditorialBookSliverList(items),
        const SliverToBoxAdapter(child: SizedBox(height: 112)),
      ],
    );
  }

  SliverList _buildEditorialBookSliverList(List<ShelfBookItem> items) {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final item = items[index];
          final cs = Theme.of(context).colorScheme;
          final tokens = AppThemeTokens.of(context);
          final code = GalleryBookCover.formatCatalogCode(
            item.book.id,
            item.book.isLocal,
            index,
          );
          final progressLabel = item.progress != null && item.chapterCount > 0
              ? '${item.progress!.chapterIndex + 1}/${item.chapterCount}'
              : '未读';

          return Column(
            children: [
              InkWell(
                onTap: () => _openBookDetail(item),
                onLongPress: () => _confirmDelete(item),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 58,
                        height: 82,
                        child: GalleryBookCover(
                          coverUrl: item.book.coverUrl,
                          title: item.book.title,
                          author: item.book.author,
                          sourceId: item.book.sourceId,
                          isLocal: item.book.isLocal,
                          compact: true,
                          showJacketFrame: false,
                          sourceEngine: widget.sourceEngine,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              code,
                              style: TextStyle(
                                fontSize: 10.5,
                                letterSpacing: 1.1,
                                fontWeight: FontWeight.w500,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              item.book.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                height: 1.25,
                                color: cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              item.book.author.isNotEmpty
                                  ? item.book.author
                                  : (_sourceNames[item.book.sourceId] ??
                                      item.book.sourceId),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Material(
                            color: tokens.cardSurface.withValues(alpha: 0.9),
                            shape: CircleBorder(
                              side: BorderSide(
                                color: tokens.cardBorderColor.withValues(
                                  alpha: 0.7,
                                ),
                              ),
                            ),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => _showBookQuickMenu(item),
                              child: SizedBox(
                                width: 38,
                                height: 38,
                                child: Icon(
                                  Icons.more_horiz_rounded,
                                  size: 18,
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            progressLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (index < items.length - 1)
                Divider(
                  height: 1,
                  indent: 20,
                  endIndent: 20,
                  color: cs.outlineVariant.withValues(alpha: 0.55),
                ),
            ],
          );
        },
        childCount: items.length,
      ),
    );
  }

  Future<void> _showBookQuickMenu(ShelfBookItem item) async {
    AppHaptics.button();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.menu_book_rounded),
                title: Text(item.progress != null ? '继续阅读' : '开始阅读'),
                onTap: () {
                  Navigator.pop(context);
                  _openBook(item);
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('书籍详情与目录'),
                onTap: () {
                  Navigator.pop(context);
                  _openBookDetail(item);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('移出书架'),
                onTap: () {
                  Navigator.pop(context);
                  _confirmDelete(item);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.child,
    required this.tooltip,
    required this.onTap,
  });

  final Widget child;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: tokens.cardSurface.withValues(alpha: 0.92),
        shape: CircleBorder(
          side: BorderSide(
            color: tokens.cardBorderColor.withValues(alpha: 0.75),
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 40, height: 40, child: Center(child: child)),
        ),
      ),
    );
  }
}

class _EmptyShelfView extends StatelessWidget {
  const _EmptyShelfView({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.menu_book_rounded,
              size: 56,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              '书架还是空的',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '去「发现」页逛轻小说文库榜单加入书架，或点击下方导入本地 TXT / EPUB。',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onImport,
              icon: const Icon(Icons.file_open_rounded),
              label: const Text('导入本地 TXT / EPUB'),
            ),
          ],
        ),
      ),
    );
  }
}
