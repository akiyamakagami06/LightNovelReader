import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/local/local_book_importer.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../reader/reader_page.dart';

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
  bool _gridMode = true;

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
        title: const Text('书架'),
        actions: [
          IconButton(
            tooltip: _gridMode ? '切换列表视图' : '切换网格视图',
            onPressed: () => setState(() => _gridMode = !_gridMode),
            icon: Icon(_gridMode ? Icons.view_list_rounded : Icons.grid_view_rounded),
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
                  child: _gridMode ? _buildGrid() : _buildList(),
                ),
    );
  }

  Widget _buildGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 16,
        crossAxisSpacing: 12,
        childAspectRatio: 0.62,
      ),
      itemCount: _items.length,
      itemBuilder: (context, index) {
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
    );
  }

  Widget _buildList() {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 84),
      itemBuilder: (context, index) {
        final item = _items[index];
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
          ),
          subtitle: Text(
            '${item.book.isLocal ? '本地' : item.book.sourceId} · ${item.chapterCount} 章'
            '${item.book.author.isNotEmpty ? ' · ${item.book.author}' : ''}',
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
    final hasLocalCover =
        book.coverUrl.isNotEmpty && !book.coverUrl.startsWith('http') && File(book.coverUrl).existsSync();

    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 6 : 10),
      child: Container(
        color: scheme.surfaceContainerHighest,
        child: hasLocalCover
            ? Image.file(File(book.coverUrl), fit: BoxFit.cover)
            : Padding(
                padding: EdgeInsets.all(compact ? 4 : 10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!compact)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          book.isLocal ? '本地' : '在线',
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    Text(
                      book.title,
                      maxLines: compact ? 2 : 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 9 : 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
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
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '可以先导入本地 TXT 或 EPUB 轻小说测试；在线书源将在阶段 3 接入。',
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
