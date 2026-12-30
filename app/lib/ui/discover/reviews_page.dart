import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../../data/source/wenku_native_service.dart';
import 'web_action_page.dart';

class ReviewsPage extends StatefulWidget {
  const ReviewsPage({
    super.key,
    required this.engine,
    required this.source,
    required this.bookTitle,
    required this.aid,
  });

  final BookSourceEngine engine;
  final BookSource source;
  final String bookTitle;
  final int aid;

  @override
  State<ReviewsPage> createState() => _ReviewsPageState();
}

class _ReviewsPageState extends State<ReviewsPage> {
  List<WenkuReviewItem> _items = const [];
  int _page = 1;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(page: 1);
  }

  Future<void> _load({required int page}) async {
    setState(() {
      _loading = true;
      _error = null;
      _page = page;
    });
    try {
      final list = await WenkuNativeService(widget.engine).fetchReviews(
        widget.source,
        widget.aid,
        page: page,
      );
      if (!mounted) return;
      setState(() {
        _items = page == 1 ? list : [..._items, ...list];
        if (_items.isEmpty) _error = '暂无书评';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e'.replaceFirst('FormatException: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openWebReviewPage(String url, String title) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => WebActionPage(title: title, url: url),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final webReviewsUrl = '$base/modules/article/reviews.php?aid=${widget.aid}';

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.bookTitle} · 书评'),
        actions: [
          TextButton.icon(
            onPressed: () =>
                _openWebReviewPage(webReviewsUrl, '${widget.bookTitle} · 发表书评'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('发书评'),
          ),
        ],
      ),
      body: _loading && _items.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _items.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        OutlinedButton(
                          onPressed: () => _load(page: 1),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _items.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    if (index == _items.length) {
                      return Center(
                        child: TextButton(
                          onPressed: _loading
                              ? null
                              : () => _load(page: _page + 1),
                          child: Text(_loading ? '加载中…' : '加载下一页书评'),
                        ),
                      );
                    }
                    final item = _items[index];
                    return Card(
                      child: ListTile(
                        title: Text(
                          item.title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            [
                              if (item.author.isNotEmpty) item.author,
                              if (item.replies.isNotEmpty) '回复 ${item.replies}',
                              if (item.time.isNotEmpty) item.time,
                            ].join(' · '),
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openWebReviewPage(item.url, item.title),
                      ),
                    );
                  },
                ),
    );
  }
}
