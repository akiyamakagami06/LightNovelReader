import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/sync/webdav_sync_service.dart';
import '../reader/reader_page.dart';

class _BookmarkWithBook {
  const _BookmarkWithBook({required this.bookmark, this.book});

  final Bookmark bookmark;
  final Book? book;
}

class BookmarksPage extends StatefulWidget {
  const BookmarksPage({
    super.key,
    required this.db,
    required this.sourceEngine,
    required this.syncManager,
  });

  final AppDatabase db;
  final BookSourceEngine sourceEngine;
  final SyncManager syncManager;

  @override
  State<BookmarksPage> createState() => _BookmarksPageState();
}

class _BookmarksPageState extends State<BookmarksPage> {
  List<_BookmarkWithBook> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final bookmarks = await widget.db.getActiveBookmarks();
    final books = await widget.db.getAllBooks();
    final bookMap = <String, Book>{for (final b in books) b.id: b};
    if (!mounted) return;
    setState(() {
      _items = [
        for (final bm in bookmarks)
          _BookmarkWithBook(bookmark: bm, book: bookMap[bm.bookId]),
      ];
      _loading = false;
    });
  }

  Future<void> _deleteBookmark(Bookmark bm) async {
    await widget.db.deleteBookmark(bm.id);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已删除书签')),
    );
  }

  String _formatDate(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '我的书签',
          style: TextStyle(
            fontFamily: 'SourceHanSerif',
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      '还没有收藏书签。\n在阅读正文时点屏幕中间 → 右上角书签图标即可添加。',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    final bm = item.bookmark;
                    final book = item.book;
                    return Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                        leading: const Icon(Icons.bookmark_rounded),
                        title: Text(
                          book?.title ?? '未知作品',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text(
                              bm.excerpt,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '第 ${bm.chapterIndex + 1} 章 · ${_formatDate(bm.updatedAt)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                        trailing: IconButton(
                          tooltip: '删除书签',
                          icon: const Icon(Icons.delete_outline_rounded, size: 20),
                          onPressed: () => _deleteBookmark(bm),
                        ),
                        onTap: book == null
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (context) => ReaderPage(
                                    db: widget.db,
                                    book: book,
                                    initialChapterIndex: bm.chapterIndex,
                                    sourceEngine: widget.sourceEngine,
                                    syncManager: widget.syncManager,
                                  ),
                                ),
                              ),
                      ),
                    );
                  },
                ),
    );
  }
}
