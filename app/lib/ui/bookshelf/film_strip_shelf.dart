import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../settings/haptics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cover_image.dart';

/// Theme-harmonious 35mm translucent archival film-strip shelf ("一卷胶片"):
/// Instead of a jarring pitch-black bar, the film strip uses a soft,
/// Monet-tinted frosted linen / smoky-charcoal acetate base that blends
/// organically with both Light and Dark themes, with punched sprocket holes
/// revealing the page background underneath and subtle Monet-colored edge codes.
class FilmStripShelf extends StatefulWidget {
  const FilmStripShelf({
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
  State<FilmStripShelf> createState() => _FilmStripShelfState();
}

class _FilmStripShelfState extends State<FilmStripShelf> {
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
      viewportFraction: 0.62,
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
    final frameCode = '${(activeIndex + 1).toString().padLeft(2, '0')}A';
    final catalogCode = GalleryBookCover.formatCatalogCode(
      active.book.id,
      active.book.isLocal,
      activeIndex,
    );

    // Soft theme-matched archival acetate strip (warm frosted ivory in Light,
    // smoky theme-tinted charcoal in Dark) — blends effortlessly with any Monet palette!
    final stripBg = isDark
        ? Color.lerp(tokens.cardSurface, cs.primary, 0.08)!
        : Color.lerp(tokens.cardSurface, cs.primary, 0.06)!;
    final stripBorder = cs.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.9);
    final holeColor = tokens.pageBackground;
    final edgeInk = cs.primary.withValues(alpha: isDark ? 0.85 : 0.78);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        // Floating Theme-Harmonious 35mm Translucent Archival Film Strip
        Container(
          height: 304,
          margin: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: stripBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: stripBorder, width: 1),
            boxShadow: [
              BoxShadow(
                color: tokens.cardShadowColor,
                blurRadius: tokens.cardShadowBlur,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: PageView.builder(
            controller: _controller,
            itemCount: _canLoop ? null : total,
            itemBuilder: (context, rawIndex) {
              final index = _wrapIndex(rawIndex);
              final item = widget.items[index];
              final delta = (rawIndex - _page).clamp(-1.5, 1.5);
              final focus = (1.0 - delta.abs()).clamp(0.0, 1.0);
              final numStr = (index + 1).toString().padLeft(2, '0');
              final code = GalleryBookCover.formatCatalogCode(
                item.book.id,
                item.book.isLocal,
                index,
              );

              return GestureDetector(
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
                child: _ArchivalFilmFrame(
                  item: item,
                  frameLabel: '${numStr}A',
                  catalogCode: code,
                  focus: focus,
                  holeColor: holeColor,
                  holeBorder: stripBorder,
                  edgeInk: edgeInk,
                  accentColor: cs.primary,
                  sourceEngine: widget.sourceEngine,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),

        // Film Lightbox Inspection Footer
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
                            'FILM ROLL 35MM · FRAME $frameCode · $catalogCode',
                            style: TextStyle(
                              fontSize: 9.5,
                              letterSpacing: 1.3,
                              fontWeight: FontWeight.w700,
                              color: cs.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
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

class _ArchivalFilmFrame extends StatelessWidget {
  const _ArchivalFilmFrame({
    required this.item,
    required this.frameLabel,
    required this.catalogCode,
    required this.focus,
    required this.holeColor,
    required this.holeBorder,
    required this.edgeInk,
    required this.accentColor,
    this.sourceEngine,
  });

  final ShelfBookItem item;
  final String frameLabel;
  final String catalogCode;
  final double focus;
  final Color holeColor;
  final Color holeBorder;
  final Color edgeInk;
  final Color accentColor;
  final BookSourceEngine? sourceEngine;

  @override
  Widget build(BuildContext context) {
    final dimOpacity = 0.56 + focus * 0.44;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      child: Column(
        children: [
          _SprocketRow(holeColor: holeColor, borderColor: holeBorder),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'LNR 400TX',
                  style: TextStyle(
                    fontSize: 8.5,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: edgeInk,
                  ),
                ),
                Text(
                  '▸ $frameLabel',
                  style: TextStyle(
                    fontSize: 8.5,
                    letterSpacing: 1.0,
                    fontWeight: FontWeight.w700,
                    color: edgeInk,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),

          // Illuminated Slide Frame Window
          Expanded(
            child: Opacity(
              opacity: dimOpacity,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: focus > 0.65
                        ? accentColor.withValues(alpha: 0.72)
                        : holeBorder,
                    width: focus > 0.65 ? 1.4 : 0.8,
                  ),
                  boxShadow: focus > 0.65
                      ? [
                          BoxShadow(
                            color: accentColor.withValues(alpha: 0.16),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : const [],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: BookCoverImage(
                    coverUrl: item.book.coverUrl,
                    title: item.book.title,
                    author: item.book.author,
                    sourceId: item.book.sourceId,
                    isLocal: item.book.isLocal,
                    borderRadius: 0,
                    sourceEngine: sourceEngine,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  catalogCode,
                  style: TextStyle(
                    fontSize: 8.0,
                    letterSpacing: 1.0,
                    color: edgeInk.withValues(alpha: 0.78),
                  ),
                ),
                Text(
                  'ARCHIVAL FILM',
                  style: TextStyle(
                    fontSize: 7.5,
                    letterSpacing: 1.1,
                    color: edgeInk.withValues(alpha: 0.56),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          _SprocketRow(holeColor: holeColor, borderColor: holeBorder),
        ],
      ),
    );
  }
}

class _SprocketRow extends StatelessWidget {
  const _SprocketRow({required this.holeColor, required this.borderColor});

  final Color holeColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 6; i++)
            Container(
              width: 14,
              height: 10,
              decoration: BoxDecoration(
                color: holeColor,
                borderRadius: BorderRadius.circular(2.5),
                border: Border.all(
                  color: borderColor.withValues(alpha: 0.7),
                  width: 0.7,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
