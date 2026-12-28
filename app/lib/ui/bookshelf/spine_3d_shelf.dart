import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';

/// 3D perspective book-spine carousel inspired by Wenku8_Flutter & MewX 2.0,
/// implemented with lightweight Matrix4 transforms (no heavy GPU shaders).
class Spine3DShelf extends StatefulWidget {
  const Spine3DShelf({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onDelete,
  });

  final List<ShelfBookItem> items;
  final ValueChanged<ShelfBookItem> onOpen;
  final ValueChanged<ShelfBookItem> onDelete;

  @override
  State<Spine3DShelf> createState() => _Spine3DShelfState();
}

class _Spine3DShelfState extends State<Spine3DShelf> {
  late final PageController _controller;
  double _page = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: 0.46)
      ..addListener(() {
        if (mounted) {
          setState(() => _page = _controller.page ?? 0);
        }
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeIndex = _page.round().clamp(0, widget.items.length - 1);
    final active = widget.items[activeIndex];
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        const SizedBox(height: 12),
        SizedBox(
          height: 290,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.items.length,
            itemBuilder: (context, index) {
              final item = widget.items[index];
              final delta = (index - _page).clamp(-1.5, 1.5);
              final absDelta = delta.abs();
              final scale = (1.0 - absDelta * 0.14).clamp(0.82, 1.0);
              final angleY = delta * 0.42;

              return Center(
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0014)
                    ..rotateY(angleY)
                    ..scaleByDouble(scale, scale, 1.0, 1.0),
                  child: GestureDetector(
                    onTap: () {
                      if (index == activeIndex) {
                        widget.onOpen(item);
                      } else {
                        _controller.animateToPage(
                          index,
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                    onLongPress: () => widget.onDelete(item),
                    child: Container(
                      width: 158,
                      height: 236,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: math.max(0.08, 0.22 - absDelta * 0.1),
                            ),
                            blurRadius: 20,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _ShelfCoverImage(book: item.book),
                          // Subtle book spine crease highlight on the left edge
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: 12,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.horizontal(
                                  left: Radius.circular(14),
                                ),
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.black.withValues(alpha: 0.25),
                                    Colors.white.withValues(alpha: 0.18),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        // Wooden / warm glass shelf ledge line
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          height: 6,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: LinearGradient(
              colors: isDark
                  ? [
                      scheme.surfaceContainerHigh,
                      scheme.outlineVariant,
                      scheme.surfaceContainerHigh,
                    ]
                  : const [
                      Color(0xFFE7DFD0),
                      Color(0xFFD5C9B4),
                      Color(0xFFE7DFD0),
                    ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        // Focused book detail card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark
                  ? scheme.surfaceContainerLow
                  : const Color(0xFFFFFDFA),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark
                    ? scheme.outlineVariant.withValues(alpha: 0.4)
                    : const Color(0xFFE8E1D3),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        active.book.isLocal ? '本地电子书' : '在线书架',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${activeIndex + 1} / ${widget.items.length}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  active.book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  active.progress?.chapterTitle.isNotEmpty == true
                      ? '上次读到：${active.progress!.chapterTitle}'
                      : '${active.book.author.isNotEmpty ? '${active.book.author} · ' : ''}共 ${active.chapterCount} 章',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => widget.onOpen(active),
                        icon: const Icon(Icons.menu_book_rounded, size: 18),
                        label: Text(
                          active.progress != null ? '继续阅读' : '开始阅读',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: '移出书架',
                      onPressed: () => widget.onDelete(active),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ShelfCoverImage extends StatelessWidget {
  const _ShelfCoverImage({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cover = book.coverUrl;

    Widget fallback() => Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer,
            scheme.surfaceContainerHighest,
          ],
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(
            Icons.auto_stories_rounded,
            size: 20,
            color: scheme.onPrimaryContainer.withValues(alpha: 0.7),
          ),
          Text(
            book.title,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
              height: 1.35,
            ),
          ),
          Text(
            book.author.isNotEmpty ? book.author : (book.isLocal ? '本地导入' : '在线轻小说'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );

    if (cover.startsWith('http://') || cover.startsWith('https://')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.network(
          cover,
          fit: BoxFit.cover,
          headers: const {'Referer': 'https://www.wenku8.net/'},
          errorBuilder: (_, _, _) => fallback(),
        ),
      );
    }
    if (cover.isNotEmpty && File(cover).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Image.file(File(cover), fit: BoxFit.cover),
      );
    }
    return fallback();
  }
}
