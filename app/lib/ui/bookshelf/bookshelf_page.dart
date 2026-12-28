import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/local/local_book_importer.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../reader/reader_page.dart';
import 'spine_3d_shelf.dart';

enum ShelfViewMode { spine3d, grid, list }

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
  List<ShelfBookItem> _items = const [];
  bool _loading = true;
  bool _importing = false;
  ShelfViewMode _viewMode = ShelfViewMode.spine3d;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final items = await widget.db.getShelfItems();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  void _cycleViewMode() {
    setState(() {
      _viewMode = switch (_viewMode) {
        ShelfViewMode.spine3d => ShelfViewMode.grid,
        ShelfViewMode.grid => ShelfViewMode.list,
        ShelfViewMode.list => ShelfViewMode.spine3d,
      };
    });
  }

  IconData _viewModeIcon() => switch (_viewMode) {
    ShelfViewMode.spine3d => Icons.grid_view_rounded,
    ShelfViewMode.grid => Icons.view_list_rounded,
    ShelfViewMode.list => Icons.view_carousel_rounded,
  };

  String _viewModeTooltip() => switch (_viewMode) {
    ShelfViewMode.spine3d => '切换封面网格',
    ShelfViewMode.grid => '切换列表视图',
    ShelfViewMode.list => '切换 3D 立体书脊',
  };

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '书架',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: _viewModeTooltip(),
            onPressed: _cycleViewMode,
            icon: Icon(_viewModeIcon()),
          ),
          IconButton(
            tooltip: '导入本地 TXT / EPUB',
            onPressed: _importing ? null : _importLocalFile,
            icon: _importing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? _EmptyShelfView(onImport: _importLocalFile)
              : RefreshIndicator(
                  onRefresh: _reload,
                  child: switch (_viewMode) {
                    ShelfViewMode.spine3d => SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 100),
                        child: Spine3DShelf(
                          items: _items,
                          onOpen: _openBook,
                          onDelete: _confirmDelete,
                        ),
                      ),
                    ShelfViewMode.grid => _buildGridWithHero(),
                    ShelfViewMode.list => _buildListWithHero(),
                  },
                ),
    );
  }

  Widget _buildContinueReadingHero(ShelfBookItem recent) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? scheme.surfaceContainerLow : const Color(0xFFFFFDFA),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark
              ? scheme.outlineVariant.withValues(alpha: 0.4)
              : const Color(0xFFE8E1D3),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            height: 76,
            child: _BookCoverCard(book: recent.book, compact: true),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '继续阅读',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  recent.book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  recent.progress?.chapterTitle.isNotEmpty == true
                      ? recent.progress!.chapterTitle
                      : '共 ${recent.chapterCount} 章',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () => _openBook(recent),
            child: const Text('续读'),
          ),
        ],
      ),
    );
  }

  Widget _buildGridWithHero() {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _buildContinueReadingHero(_items.first)),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 16,
              crossAxisSpacing: 12,
              childAspectRatio: 0.60,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = _items[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _openBook(item),
                  onLongPress: () => _confirmDelete(item),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _BookCoverCard(book: item.book)),
                      const SizedBox(height: 6),
                      Text(
                        item.book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        item.progress?.chapterTitle.isNotEmpty == true
                            ? item.progress!.chapterTitle
                            : '${item.chapterCount} 章',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                );
              },
              childCount: _items.length,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildListWithHero() {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 100),
      itemCount: _items.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return _buildContinueReadingHero(_items.first);
        final item = _items[index - 1];
        return ListTile(
          leading: SizedBox(
            width: 48,
            height: 68,
            child: _BookCoverCard(book: item.book, compact: true),
          ),
          title: Text(
            item.book.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '${item.book.isLocal ? '本地' : '在线'} · ${item.chapterCount} 章'
            '${item.progress?.chapterTitle.isNotEmpty == true ? ' · ${item.progress!.chapterTitle}' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            tooltip: '移出书架',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () => _confirmDelete(item),
          ),
          onTap: () => _openBook(item),
        );
      },
    );
  }
}

class _BookCoverCard extends StatelessWidget {
  const _BookCoverCard({required this.book, this.compact = false});

  final Book book;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cover = book.coverUrl;
    final isNetwork = cover.startsWith('http://') || cover.startsWith('https://');
    final isLocalFile = !isNetwork && cover.isNotEmpty && File(cover).existsSync();

    Widget fallback() => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer.withValues(alpha: 0.7),
            scheme.surfaceContainerHighest,
          ],
        ),
      ),
      padding: EdgeInsets.all(compact ? 5 : 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                book.isLocal ? '本地' : '在线',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ),
          Text(
            book.title,
            maxLines: compact ? 2 : 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compact ? 9 : 12,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(compact ? 8 : 12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(compact ? 8 : 12),
        child: isNetwork
            ? Image.network(
                cover,
                fit: BoxFit.cover,
                headers: const {'Referer': 'https://www.wenku8.net/'},
                errorBuilder: (_, _, _) => fallback(),
              )
            : isLocalFile
                ? Image.file(File(cover), fit: BoxFit.cover)
                : fallback(),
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
