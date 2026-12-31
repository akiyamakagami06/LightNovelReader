import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/local/local_book_importer.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/wenku_native_service.dart';
import '../../data/stats/reading_stats_tracker.dart';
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
    label: '书脊',
    fullLabel: '立体书架',
    icon: Icons.view_carousel_outlined,
  ),
  filmStrip(
    id: 'filmStrip',
    label: '胶片',
    fullLabel: '一卷胶片',
    icon: Icons.movie_filter_outlined,
  ),
  vinylExLibris(
    id: 'vinylExLibris',
    label: '黑胶',
    fullLabel: '黑胶书票',
    icon: Icons.album_outlined,
  );

  const ShelfViewMode({
    required this.id,
    required this.label,
    required this.fullLabel,
    required this.icon,
  });

  final String id;
  final String label;
  final String fullLabel;
  final IconData icon;

  static ShelfViewMode fromId(String? id) {
    if (id == 'grid') return filmStrip;
    return values.firstWhere((e) => e.id == id, orElse: () => spine3d);
  }
}

enum AllBooksLayout {
  journal(id: 'journal', label: '手账单', icon: Icons.view_agenda_outlined),
  magazineGrid(id: 'grid', label: '画报格', icon: Icons.grid_view_rounded);

  const AllBooksLayout({
    required this.id,
    required this.label,
    required this.icon,
  });

  final String id;
  final String label;
  final IconData icon;

  static AllBooksLayout fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => journal);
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
  static const String _stageOrderSettingKey = 'shelf.stage_order_mode';
  static const String _stageLimitSettingKey = 'shelf.stage_recent_limit';
  static const String _allBooksLayoutKey = 'shelf.all_books_layout';

  List<ShelfBookItem> _items = const [];
  Map<String, String> _sourceNames = const {};
  String _sourceFilter = 'all';
  bool _loading = true;
  bool _importing = false;
  bool _syncingCloudShelf = false;

  ShelfViewMode _viewMode = ShelfViewMode.spine3d;
  AllBooksLayout _allBooksLayout = AllBooksLayout.journal;
  String _stageOrderMode = 'recent'; // 'recent' | 'default'
  int _stageLimit = 10; // default 10; 0 means all

  int _weeklyMinutes = 0;
  int _streakDays = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final items = await widget.db.getShelfItems();
    final sources = await widget.db.getBookSources();
    final savedMode = await widget.db.getSetting(_viewModeSettingKey);
    final savedOrder = await widget.db.getSetting(_stageOrderSettingKey);
    final savedLimit = await widget.db.getSetting(_stageLimitSettingKey);
    final savedLayout = await widget.db.getSetting(_allBooksLayoutKey);
    final dailyMinutes = await ReadingStatsTracker.loadDailyMinutes(widget.db);
    final weekTotal = ReadingStatsTracker.currentWeekMinutes(
      dailyMinutes,
    ).fold<int>(0, (sum, m) => sum + m);
    final streak = ReadingStatsTracker.consecutiveDays(dailyMinutes);

    final names = <String, String>{
      'local': '本地',
      for (final s in sources) s.id: s.name,
    };
    if (!mounted) return;
    setState(() {
      _items = items;
      _sourceNames = names;
      _weeklyMinutes = weekTotal;
      _streakDays = streak;
      if (savedMode != null) {
        _viewMode = ShelfViewMode.fromId(savedMode);
      }
      if (savedLayout != null) {
        _allBooksLayout = AllBooksLayout.fromId(savedLayout);
      }
      if (savedOrder == 'recent' || savedOrder == 'default') {
        _stageOrderMode = savedOrder!;
      }
      final parsedLimit = int.tryParse(savedLimit ?? '');
      if (parsedLimit != null && parsedLimit >= 0) {
        _stageLimit = parsedLimit;
      }
      if (_sourceFilter != 'all' &&
          !items.any((i) => i.book.sourceId == _sourceFilter)) {
        _sourceFilter = 'all';
      }
      _loading = false;
    });
  }

  List<ShelfBookItem> _stageItemsFor(List<ShelfBookItem> visible) {
    if (visible.isEmpty) return const [];
    final ordered = [...visible];
    if (_stageOrderMode == 'recent') {
      ordered.sort((a, b) {
        final ta = a.progress?.updatedAt ?? a.book.updatedAt;
        final tb = b.progress?.updatedAt ?? b.book.updatedAt;
        return tb.compareTo(ta);
      });
    }
    if (_stageLimit > 0 && ordered.length > _stageLimit) {
      return ordered.take(_stageLimit).toList();
    }
    return ordered;
  }

  Future<void> _setViewMode(ShelfViewMode mode) async {
    AppHaptics.button();
    setState(() => _viewMode = mode);
    await widget.db.setSetting(_viewModeSettingKey, mode.id);
  }

  Future<void> _setAllBooksLayout(AllBooksLayout layout) async {
    AppHaptics.button();
    setState(() => _allBooksLayout = layout);
    await widget.db.setSetting(_allBooksLayoutKey, layout.id);
  }

  Future<void> _saveStageConfig({String? orderMode, int? limit}) async {
    final nextOrder = orderMode ?? _stageOrderMode;
    final nextLimit = limit ?? _stageLimit;
    setState(() {
      _stageOrderMode = nextOrder;
      _stageLimit = nextLimit;
    });
    await widget.db.setSetting(_stageOrderSettingKey, nextOrder);
    await widget.db.setSetting(_stageLimitSettingKey, '$nextLimit');
  }

  Future<void> _showStageConfigSheet() async {
    AppHaptics.button();
    var orderMode = _stageOrderMode;
    var limit = _stageLimit;
    final customController = TextEditingController(
      text: limit > 0 ? '$limit' : '10',
    );

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final cs = Theme.of(context).colorScheme;
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  MediaQuery.of(context).viewInsets.bottom + 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '展台显示数量设置',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '控制上方立体书架 / 胶片 / 黑胶展示的本数（默认最近阅读 10 本），下方「全部书目」始终保留完整藏书。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '排序方式',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      children: [
                        ChoiceChip(
                          label: const Text('最近阅读优先'),
                          selected: orderMode == 'recent',
                          onSelected: (_) {
                            setSheetState(() => orderMode = 'recent');
                            _saveStageConfig(orderMode: orderMode);
                          },
                        ),
                        ChoiceChip(
                          label: const Text('书架默认顺序'),
                          selected: orderMode == 'default',
                          onSelected: (_) {
                            setSheetState(() => orderMode = 'default');
                            _saveStageConfig(orderMode: orderMode);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '显示数量（快捷选择）',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final n in const [5, 8, 10, 15, 20, 0])
                          ChoiceChip(
                            label: Text(n == 0 ? '全部' : '$n 本'),
                            selected: limit == n,
                            onSelected: (_) {
                              setSheetState(() {
                                limit = n;
                                if (n > 0) customController.text = '$n';
                              });
                              _saveStageConfig(limit: n);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '自定义数量（自由输入任意本数）',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: customController,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              hintText: '输入正整数，例如 12',
                              suffixText: '本',
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          onPressed: () {
                            final parsed = int.tryParse(
                              customController.text.trim(),
                            );
                            if (parsed != null && parsed > 0) {
                              setSheetState(() => limit = parsed);
                              _saveStageConfig(limit: parsed);
                              Navigator.pop(context);
                            }
                          },
                          child: const Text('应用'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    customController.dispose();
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
    if (widget.syncManager != null) {
      await widget.syncManager!.syncSilentlyIfEnabled();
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
    final book = item.book;
    final aid = (!book.isLocal && book.sourceId == 'wenku8_web')
        ? WenkuNativeService.extractAid(book.localPath)
        : null;
    final canRemoveWenkuCloud =
        aid != null &&
        widget.sourceEngine != null &&
        await widget.sourceEngine!.hasCookie('wenku8_web');
    if (!mounted) return;

    var keepProgress = true;
    var clearCacheFiles = true;
    var removeWenkuCloud = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('移出书架'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (book.isLocal) ...[
                Text(
                  '确定将《${book.title}》移出书架并清理 App 内置副本吗？',
                ),
                const SizedBox(height: 6),
                Text(
                  '不会删除你手机里原本保存的 TXT / EPUB 原文件。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('保留阅读进度与书签'),
                  subtitle: const Text('以后重新导入同一文件可自动续读'),
                  value: keepProgress,
                  onChanged: (v) =>
                      setDialogState(() => keepProgress = v ?? true),
                ),
              ] else ...[
                Text('选择《${book.title}》的移出方式：'),
                const SizedBox(height: 8),
                if (canRemoveWenkuCloud)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('同时移出文库云端书架'),
                    subtitle: const Text('不勾选则仅移出本地书架'),
                    value: removeWenkuCloud,
                    onChanged: (v) =>
                        setDialogState(() => removeWenkuCloud = v ?? false),
                  ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('同时清理本书已缓存的章节'),
                  subtitle: const Text('取消勾选可保留离线缓存'),
                  value: clearCacheFiles,
                  onChanged: (v) =>
                      setDialogState(() => clearCacheFiles = v ?? true),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('移出'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;

    await widget.importer.removeBookAndFiles(
      book,
      keepProgress: book.isLocal && keepProgress,
      clearCacheFiles: clearCacheFiles,
    );

    String? cloudNotice;
    if (removeWenkuCloud && aid != null && widget.sourceEngine != null) {
      try {
        final sources = await widget.db.getBookSources();
        final wenku = sources.where((s) => s.id == 'wenku8_web').firstOrNull;
        if (wenku != null) {
          cloudNotice = await WenkuNativeService(
            widget.sourceEngine!,
          ).removeFromCloudShelf(wenku, aid);
        }
      } catch (e) {
        cloudNotice =
            '本地已移出，但文库云端移出失败：${'$e'.replaceFirst('FormatException: ', '')}';
      }
    }

    if (widget.syncManager != null) {
      unawaited(widget.syncManager!.syncSilentlyIfEnabled());
    }
    await _reload();
    if (cloudNotice != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(cloudNotice)),
      );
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

  String get _weeklyReadLabel {
    if (_weeklyMinutes <= 0) return '本周刚开始阅读';
    if (_weeklyMinutes < 60) return '本周已读 $_weeklyMinutes 分钟';
    final hours = (_weeklyMinutes / 60).toStringAsFixed(1);
    return '本周已读 $hours 小时';
  }

  String get _stageCountLabel {
    final prefix = _stageOrderMode == 'recent' ? '最近' : '前';
    return _stageLimit == 0 ? '展示全部' : '$prefix $_stageLimit 本';
  }

  /// Kinfolk / Leica Magazine Masthead + Hobonichi Weekly Reading Stats
  Widget _buildMagazineMasthead(
    BuildContext context,
    List<ShelfBookItem> visible,
  ) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    final filterLabel = _sourceFilter == 'all'
        ? '全部书籍'
        : (_sourceNames[_sourceFilter] ?? _sourceFilter);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top companion strip: Monet accent dot + weekly reading time + streak pill
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: cs.primary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _weeklyReadLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              if (_streakDays > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '连续 $_streakDays 天',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Asymmetric Masthead: Serif title on left + minimal underline mode tabs on right
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '藏书志',
                style: TextStyle(
                  fontFamily: 'SourceHanSerif',
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${visible.length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              const Spacer(),
              if (_items.isNotEmpty)
                Row(
                  children: [
                    for (final mode in ShelfViewMode.values)
                      Padding(
                        padding: const EdgeInsets.only(left: 14),
                        child: GestureDetector(
                          onTap: () => _setViewMode(mode),
                          child: Container(
                            padding: const EdgeInsets.only(bottom: 4),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: _viewMode == mode
                                      ? cs.primary
                                      : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                            child: Text(
                              mode.label,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: _viewMode == mode
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: _viewMode == mode
                                    ? cs.onSurface
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(
            height: 1,
            color: cs.outlineVariant.withValues(alpha: 0.75),
          ),

          // Compact utility strip: Source filter + Stage count (Recent 10 / Custom) + Sync/Import
          if (_items.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _showSourceFilterSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.cardSurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: tokens.cardBorderColor.withValues(alpha: 0.8),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          filterLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: _showStageConfigSheet,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.cardSurface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: tokens.cardBorderColor.withValues(alpha: 0.8),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tune_rounded, size: 14, color: cs.primary),
                        const SizedBox(width: 5),
                        Text(
                          _stageCountLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                if (widget.sourceEngine != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '同步文库云书架',
                    onPressed: _syncingCloudShelf ? null : _syncWenkuCloudShelf,
                    icon: _syncingCloudShelf
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_download_outlined, size: 19),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '导入本地 TXT / EPUB',
                  onPressed: _importing ? null : _importLocalFile,
                  icon: _importing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add_rounded, size: 22),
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
    final stageItems = _stageItemsFor(visibleItems);
    final tokens = AppThemeTokens.of(context);

    Widget content = SafeArea(
      bottom: false,
      child: Column(
        children: [
          _buildMagazineMasthead(context, visibleItems),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? _EmptyShelfView(onImport: _importLocalFile)
                    : RefreshIndicator(
                        onRefresh: _handlePullRefresh,
                        child: visibleItems.isEmpty
                            ? const Center(child: Text('该分类下暂无书籍'))
                            : _buildStageWithAllBooks(
                                items: visibleItems,
                                stage: switch (_viewMode) {
                                  ShelfViewMode.spine3d => Spine3DShelf(
                                      items: stageItems,
                                      onOpen: _openBook,
                                      onOpenDetail: _openBookDetail,
                                      onDelete: _confirmDelete,
                                      sourceEngine: widget.sourceEngine,
                                    ),
                                  ShelfViewMode.filmStrip => FilmStripShelf(
                                      items: stageItems,
                                      onOpen: _openBook,
                                      onOpenDetail: _openBookDetail,
                                      onDelete: _confirmDelete,
                                      sourceEngine: widget.sourceEngine,
                                    ),
                                  ShelfViewMode.vinylExLibris =>
                                    VinylExLibrisShelf(
                                      items: stageItems,
                                      onOpen: _openBook,
                                      onOpenDetail: _openBookDetail,
                                      onDelete: _confirmDelete,
                                      sourceEngine: widget.sourceEngine,
                                    ),
                                },
                              ),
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

  Widget _buildStageWithAllBooks({
    required List<ShelfBookItem> items,
    required Widget stage,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(child: stage),
        // "全部书目" Header with Journal List / Magazine Grid switcher
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
            child: Column(
              children: [
                Divider(
                  height: 1,
                  color: cs.outlineVariant.withValues(alpha: 0.7),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text(
                      '藏书单',
                      style: TextStyle(
                        fontFamily: 'SourceHanSerif',
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${items.length} 本',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: tokens.cardSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.cardBorderColor.withValues(alpha: 0.8),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final layout in AllBooksLayout.values)
                            GestureDetector(
                              onTap: () => _setAllBooksLayout(layout),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: _allBooksLayout == layout
                                      ? cs.primary.withValues(alpha: 0.14)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      layout.icon,
                                      size: 14,
                                      color: _allBooksLayout == layout
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      layout.label,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: _allBooksLayout == layout
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _allBooksLayout == layout
                                            ? cs.primary
                                            : cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_allBooksLayout == AllBooksLayout.journal)
          _buildJournalBookSliverList(items)
        else
          _buildMagazineBookSliverGrid(items),
        const SliverToBoxAdapter(child: SizedBox(height: 116)),
      ],
    );
  }

  /// Direction 3 Hobonichi Journal Bookplate List ("手账藏书单")
  SliverList _buildJournalBookSliverList(List<ShelfBookItem> items) {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final item = items[index];
          final cs = Theme.of(context).colorScheme;
          final tokens = AppThemeTokens.of(context);
          final author = cleanBookAuthor(item.book.author, item.book.title);
          final hasProgress = item.progress != null && item.chapterCount > 0;
          final progressLabel = hasProgress
              ? '${item.progress!.chapterIndex + 1}/${item.chapterCount}'
              : '未读';

          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Material(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => _openBookDetail(item),
                onLongPress: () => _confirmDelete(item),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: tokens.cardBorderColor.withValues(alpha: 0.85),
                    ),
                  ),
                  child: Row(
                    children: [
                      // Hobonichi vertical bookmark ribbon stripe
                      Container(
                        width: 4,
                        height: 62,
                        decoration: BoxDecoration(
                          color: hasProgress
                              ? cs.primary
                              : cs.primary.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 48,
                        height: 68,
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.book.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                height: 1.25,
                                color: cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              author.isNotEmpty
                                  ? author
                                  : (_sourceNames[item.book.sourceId] ??
                                      item.book.sourceId),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primary.withValues(
                                alpha: hasProgress ? 0.14 : 0.06,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              progressLabel,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: hasProgress
                                    ? cs.primary
                                    : cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
                            icon: Icon(
                              Icons.more_horiz_rounded,
                              size: 18,
                              color: cs.onSurfaceVariant,
                            ),
                            onPressed: () => _showBookQuickMenu(item),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
        childCount: items.length,
      ),
    );
  }

  /// Direction 2 Kinfolk Two-Column Editorial Magazine Grid ("画报宫格")
  SliverPadding _buildMagazineBookSliverGrid(List<ShelfBookItem> items) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 20,
          crossAxisSpacing: 16,
          childAspectRatio: 0.60,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final item = items[index];
            final cs = Theme.of(context).colorScheme;
            final author = cleanBookAuthor(item.book.author, item.book.title);
            final hasProgress = item.progress != null && item.chapterCount > 0;
            final progressLabel = hasProgress
                ? '${item.progress!.chapterIndex + 1}/${item.chapterCount}'
                : '未读';

            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _openBookDetail(item),
              onLongPress: () => _showBookQuickMenu(item),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: GalleryBookCover(
                      coverUrl: item.book.coverUrl,
                      title: item.book.title,
                      author: item.book.author,
                      sourceId: item.book.sourceId,
                      isLocal: item.book.isLocal,
                      showJacketFrame: false,
                      sourceEngine: widget.sourceEngine,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SourceHanSerif',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          author.isNotEmpty
                              ? author
                              : (_sourceNames[item.book.sourceId] ??
                                  item.book.sourceId),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        progressLabel,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: hasProgress ? cs.primary : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
          childCount: items.length,
        ),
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
