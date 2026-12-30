import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../settings/haptics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cover_image.dart';

/// Museum exhibition wall stage ("封面画廊"):
/// Displays one framed light-novel cover painting at a time with horizontal
/// swipeable infinite wrap-around, overhead subtle gallery spotlight, wide
/// archival mat board, and a clean museum wall plaque underneath.
class ArtGalleryShelf extends StatefulWidget {
  const ArtGalleryShelf({
    super.key,
    required this.items,
    required this.onOpen,
    required this.onOpenDetail,
    required this.onDelete,
    this.sourceEngine,
  });

  final List<ShelfBookItem> items;
  final ValueChanged<ShelfBookItem> onOpen;
  final ValueChanged<ShelfBookItem> onOpenDetail;
  final ValueChanged<ShelfBookItem> onDelete;
  final BookSourceEngine? sourceEngine;

  @override
  State<ArtGalleryShelf> createState() => _ArtGalleryShelfState();
}

class _ArtGalleryShelfState extends State<ArtGalleryShelf> {
  static const int _loopBase = 10000;
  late final PageController _controller;
  double _page = 0;
  int _lastHapticPage = 0;

  bool get _canLoop => widget.items.length > 1;

  int _wrapIndex(int rawPage) {
    final total = widget.items.length;
    if (total <= 1) return 0;
    return ((rawPage - _loopBase) % total + total) % total;
  }

  @override
  void initState() {
    super.initState();
    final initial = _canLoop ? _loopBase : 0;
    _page = initial.toDouble();
    _lastHapticPage = initial;
    _controller = PageController(
      initialPage: initial,
      viewportFraction: 0.72,
    )..addListener(() {
        if (!mounted) return;
        final next = _controller.page ?? _page;
        final rounded = next.round();
        if (rounded != _lastHapticPage) {
          _lastHapticPage = rounded;
          AppHaptics.shelfScroll();
        }
        setState(() => _page = next);
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _step(int delta) {
    if (!_canLoop) return;
    AppHaptics.button();
    final target = _page.round() + delta;
    if (AppHaptics.current.reduceMotion) {
      _controller.jumpToPage(target);
    } else {
      _controller.animateToPage(
        target,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.items.length;
    final activeIndex = _wrapIndex(_page.round());
    final active = widget.items[activeIndex];
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final frameOuterColor = isDark
        ? const Color(0xFF3E3A34)
        : const Color(0xFF2C2824);
    final matBoardColor = isDark
        ? const Color(0xFF23211F)
        : const Color(0xFFFAF8F3);
    final catalogCode = GalleryBookCover.formatCatalogCode(
      active.book.id,
      active.book.isLocal,
      activeIndex,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        // Swipeable One-by-One Exhibition Wall
        Stack(
          alignment: Alignment.topCenter,
          children: [
            // Soft overhead museum gallery spotlight wash
            IgnorePointer(
              child: Container(
                height: 110,
                margin: const EdgeInsets.symmetric(horizontal: 42),
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.topCenter,
                    radius: 1.0,
                    colors: [
                      (isDark ? Colors.white : const Color(0xFFFFF4DC))
                          .withValues(alpha: isDark ? 0.08 : 0.65),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 308,
              child: PageView.builder(
                controller: _controller,
                itemCount: _canLoop ? null : total,
                itemBuilder: (context, rawIndex) {
                  final index = _wrapIndex(rawIndex);
                  final item = widget.items[index];
                  final delta = (rawIndex - _page).clamp(-1.5, 1.5);
                  final focus = (1.0 - delta.abs()).clamp(0.0, 1.0);
                  final scale = 0.86 + focus * 0.14;
                  final opacity = 0.55 + focus * 0.45;

                  return Center(
                    child: Opacity(
                      opacity: opacity,
                      child: Transform.scale(
                        scale: scale,
                        child: GestureDetector(
                          onTap: () {
                            AppHaptics.button();
                            if (rawIndex == _page.round()) {
                              widget.onOpenDetail(item);
                            } else {
                              _controller.animateToPage(
                                rawIndex,
                                duration: const Duration(milliseconds: 280),
                                curve: Curves.easeOutCubic,
                              );
                            }
                          },
                          onLongPress: () {
                            AppHaptics.longPress();
                            widget.onDelete(item);
                          },
                          child: Container(
                            width: 214,
                            height: 284,
                            decoration: BoxDecoration(
                              color: frameOuterColor,
                              borderRadius: BorderRadius.circular(4),
                              boxShadow: [
                                BoxShadow(
                                  color: tokens.coverShadowColor.withValues(
                                    alpha: isDark ? 0.52 : 0.26,
                                  ),
                                  blurRadius: 24,
                                  offset: const Offset(0, 14),
                                ),
                              ],
                            ),
                            padding: const EdgeInsets.all(7),
                            child: Container(
                              color: matBoardColor,
                              padding: const EdgeInsets.all(14),
                              child: Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.35 : 0.15,
                                    ),
                                    width: 0.9,
                                  ),
                                ),
                                child: BookCoverImage(
                                  coverUrl: item.book.coverUrl,
                                  title: item.book.title,
                                  author: item.book.author,
                                  sourceId: item.book.sourceId,
                                  isLocal: item.book.isLocal,
                                  borderRadius: 0,
                                  sourceEngine: widget.sourceEngine,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Museum Wall Plaque & Pager
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => widget.onOpenDetail(active),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'EXHIBITION · $catalogCode',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w700,
                              color: cs.primary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            active.book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            active.book.author.isNotEmpty
                                ? '${active.book.author} · ${active.progress?.chapterTitle.isNotEmpty == true ? active.progress!.chapterTitle : '共 ${active.chapterCount} 章'}'
                                : '共 ${active.chapterCount} 章',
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
                  ),
                  const SizedBox(width: 12),
                  Material(
                    color: tokens.cardSurface,
                    shape: CircleBorder(
                      side: BorderSide(
                        color: tokens.cardBorderColor.withValues(alpha: 0.9),
                      ),
                    ),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        AppHaptics.button();
                        widget.onOpen(active);
                      },
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(
                          Icons.north_east_rounded,
                          size: 20,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () {
                      AppHaptics.button();
                      widget.onOpenDetail(active);
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.menu_book_outlined, size: 15),
                    label: const Text('详情与目录', style: TextStyle(fontSize: 12.5)),
                  ),
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _canLoop ? () => _step(-1) : null,
                    icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  ),
                  Text(
                    '${(activeIndex + 1).toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontSize: 12,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: _canLoop ? () => _step(1) : null,
                    icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
