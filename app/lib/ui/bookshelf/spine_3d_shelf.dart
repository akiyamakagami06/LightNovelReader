import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../settings/haptics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cover_image.dart';

/// True 3-face isometric standing book-spine shelf:
/// - Ultra-slim Japanese bunko spine (`17px` wide)
/// - Airy breathing spacing (`34px` pitch) so neighboring covers peek cleanly
/// - Pure left-to-right physical paint order so book `i+1` naturally tucks
///   slightly over the lower-right corner of the lifted active book (real 3D occlusion!)
/// - Seamless infinite circular wrap-around
class Spine3DShelf extends StatefulWidget {
  const Spine3DShelf({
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
  State<Spine3DShelf> createState() => _Spine3DShelfState();
}

class _Spine3DShelfState extends State<Spine3DShelf>
    with SingleTickerProviderStateMixin {
  double _position = 0;
  int _lastHapticSlot = 0;
  late final AnimationController _animController;
  Animation<double>? _snapAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    )..addListener(() {
        final anim = _snapAnim;
        if (anim != null && mounted) {
          _setPosition(anim.value);
        }
      });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  int _wrapIndex(int slot, int total) => ((slot % total) + total) % total;

  void _setPosition(double next) {
    final total = widget.items.length;
    final effective = total <= 1 ? 0.0 : next;
    final rounded = effective.round();
    if (rounded != _lastHapticSlot) {
      _lastHapticSlot = rounded;
      AppHaptics.shelfScroll();
    }
    setState(() => _position = effective);
  }

  void _animateToSlot(int targetSlot) {
    final target = widget.items.length <= 1 ? 0.0 : targetSlot.toDouble();
    if (AppHaptics.current.reduceMotion) {
      _setPosition(target);
      return;
    }
    _snapAnim = Tween<double>(begin: _position, end: target).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.items.length;
    final activeSlot = total <= 1 ? 0 : _position.round();
    final activeIndex = _wrapIndex(activeSlot, total);
    final active = widget.items[activeIndex];
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = AppThemeTokens.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _animController.stop(),
          onHorizontalDragUpdate: (details) {
            if (total <= 1) return;
            _setPosition(_position - details.delta.dx / 42.0);
          },
          onHorizontalDragEnd: (details) {
            if (total <= 1) return;
            final vx = details.primaryVelocity ?? 0;
            var target = _position.round();
            if (vx < -220) {
              target = _position.floor() + 1;
            } else if (vx > 220) {
              target = _position.ceil() - 1;
            }
            _animateToSlot(target);
          },
          child: SizedBox(
            height: 332,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final centerX = constraints.maxWidth / 2;
                final visibleRadius = total <= 1 ? 0 : 6;
                final minSlot = activeSlot - visibleRadius;
                final maxSlot = activeSlot + visibleRadius;

                // Pure left-to-right paint order: preserves authentic physical 3D
                // occlusion where book `active+1` subtly tucks in front of the
                // lower-right corner of the lifted active book!
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (var slot = minSlot; slot <= maxSlot; slot++)
                      _buildPositionedBook(
                        context: context,
                        slot: slot,
                        bookIndex: _wrapIndex(slot, total),
                        centerX: centerX,
                        isDark: isDark,
                        shadowColor: tokens.coverShadowColor,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Editorial bottom metadata bar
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
                            active.book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              color: cs.onSurface,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _subtitleFor(active),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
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
              const SizedBox(height: 14),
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
                    onPressed: total > 1
                        ? () {
                            AppHaptics.button();
                            _animateToSlot(activeSlot - 1);
                          }
                        : null,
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
                    onPressed: total > 1
                        ? () {
                            AppHaptics.button();
                            _animateToSlot(activeSlot + 1);
                          }
                        : null,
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

  Widget _buildPositionedBook({
    required BuildContext context,
    required int slot,
    required int bookIndex,
    required double centerX,
    required bool isDark,
    required Color shadowColor,
  }) {
    final item = widget.items[bookIndex];
    final delta = slot - _position;
    final absDelta = delta.abs();
    final focus = (1.0 - absDelta).clamp(0.0, 1.0);

    // Airy spacing (`34px` pitch for `17px` slim spines) + `68px` right opening
    // so book `active+1` sits at `x + 102px`, naturally overlapping the bottom-right
    // corner of the lifted active book (`x + 121px`) for real physical depth.
    const spineSpacing = 34.0;
    final rightOpeningGap = delta > 0 ? 68.0 * math.min(1.0, delta) : 0.0;
    final x = centerX - 60.0 + delta * spineSpacing + rightOpeningGap;
    final y = 90.0 - 54.0 * focus;

    return Positioned(
      left: x,
      top: y,
      child: GestureDetector(
        onTap: () {
          AppHaptics.button();
          if (slot == _position.round()) {
            widget.onOpenDetail(item);
          } else {
            _animateToSlot(slot);
          }
        },
        onLongPress: () {
          AppHaptics.longPress();
          widget.onDelete(item);
        },
        child: _True3DStandingBook(
          item: item,
          index: bookIndex,
          isFocused: focus > 0.55,
          isDark: isDark,
          shadowColor: shadowColor,
          sourceEngine: widget.sourceEngine,
        ),
      ),
    );
  }

  String _subtitleFor(ShelfBookItem item) {
    final parts = <String>[];
    if (item.book.author.isNotEmpty) {
      parts.add(item.book.author);
    }
    if (item.progress?.chapterTitle.isNotEmpty == true) {
      parts.add(item.progress!.chapterTitle);
    } else {
      parts.add(
        item.book.isLocal
            ? '本地藏书 · ${item.chapterCount} 章'
            : '共 ${item.chapterCount} 章',
      );
    }
    return parts.join(' · ');
  }
}

/// Ultra-slim 3-face isometric Japanese bunko volume (`17px` spine).
class _True3DStandingBook extends StatelessWidget {
  const _True3DStandingBook({
    required this.item,
    required this.index,
    required this.isFocused,
    required this.isDark,
    required this.shadowColor,
    this.sourceEngine,
  });

  final ShelfBookItem item;
  final int index;
  final bool isFocused;
  final bool isDark;
  final Color shadowColor;
  final BookSourceEngine? sourceEngine;

  static const double _spineWidth = 17.0;
  static const double _coverWidth = 104.0;
  static const double _bookHeight = 216.0;
  static const double _skewAngle = -0.30;
  static const double _riseY = 32.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final spineBg = isDark ? const Color(0xFF2B2A28) : const Color(0xFFF3F2EE);
    final coverBg = isDark ? const Color(0xFF1F1E1C) : const Color(0xFFFCFBF8);
    final topBg = isDark ? const Color(0xFF353330) : const Color(0xFFE9E6DF);
    final hairline = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.13);

    final numLabel = (index + 1).toString().padLeft(2, '0');
    final noLabel = 'NO.${(index + 1).toString().padLeft(3, '0')}';
    final catalogCode = GalleryBookCover.formatCatalogCode(
      item.book.id,
      item.book.isLocal,
      index,
    );

    return SizedBox(
      width: _spineWidth + _coverWidth + 4,
      height: _bookHeight + _riseY + 8,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Face 3: Ultra-slim top isometric paper bevel
          Positioned(
            left: 0,
            top: 0,
            child: CustomPaint(
              size: const Size(_spineWidth + _coverWidth, _riseY + 6),
              painter: _BookTopEdgePainter(
                spineWidth: _spineWidth,
                coverWidth: _coverWidth,
                riseY: _riseY,
                fillColor: topBg,
                strokeColor: hairline,
              ),
            ),
          ),

          // Face 2: Receding Front Cover
          Positioned(
            left: _spineWidth,
            top: _riseY,
            child: Transform(
              alignment: Alignment.topLeft,
              transform: Matrix4.skewY(_skewAngle),
              child: Container(
                width: _coverWidth,
                height: _bookHeight,
                decoration: BoxDecoration(
                  color: coverBg,
                  border: Border.all(color: hairline, width: 0.8),
                  boxShadow: [
                    BoxShadow(
                      color: shadowColor.withValues(
                        alpha: isFocused ? 0.20 : 0.08,
                      ),
                      blurRadius: isFocused ? 18 : 7,
                      offset: Offset(isFocused ? 6 : 2, isFocused ? 12 : 5),
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      noLabel,
                      style: TextStyle(
                        fontSize: 9.0,
                        letterSpacing: 0.9,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant.withValues(alpha: 0.78),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: hairline, width: 0.6),
                        ),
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
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        catalogCode,
                        style: TextStyle(
                          fontSize: 8.2,
                          letterSpacing: 0.8,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.74),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Face 1: Ultra-Slim Vertical Front-Facing Spine
          Positioned(
            left: 0,
            top: _riseY,
            child: Container(
              width: _spineWidth,
              height: _bookHeight,
              decoration: BoxDecoration(
                color: spineBg,
                border: Border.all(color: hairline, width: 0.8),
                boxShadow: [
                  BoxShadow(
                    color: shadowColor.withValues(
                      alpha: isFocused ? 0.14 : 0.06,
                    ),
                    blurRadius: isFocused ? 10 : 5,
                    offset: const Offset(-2, 6),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  Text(
                    numLabel,
                    style: TextStyle(
                      fontSize: 7.8,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                      color: cs.onSurfaceVariant.withValues(alpha: 0.80),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Center(
                      child: _VerticalSpineTitle(
                        title: item.book.title,
                        color: cs.onSurface.withValues(alpha: 0.90),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    width: 4.5,
                    height: 4.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: cs.onSurfaceVariant.withValues(alpha: 0.55),
                        width: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookTopEdgePainter extends CustomPainter {
  const _BookTopEdgePainter({
    required this.spineWidth,
    required this.coverWidth,
    required this.riseY,
    required this.fillColor,
    required this.strokeColor,
  });

  final double spineWidth;
  final double coverWidth;
  final double riseY;
  final Color fillColor;
  final Color strokeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, riseY)
      ..lineTo(spineWidth, riseY)
      ..lineTo(spineWidth + coverWidth, 0)
      ..lineTo(coverWidth, 0)
      ..close();

    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = strokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7,
    );
  }

  @override
  bool shouldRepaint(covariant _BookTopEdgePainter oldDelegate) {
    return oldDelegate.fillColor != fillColor ||
        oldDelegate.strokeColor != strokeColor;
  }
}

class _VerticalSpineTitle extends StatelessWidget {
  const _VerticalSpineTitle({required this.title, required this.color});

  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final chars = title.runes.map((r) => String.fromCharCode(r)).toList();
    const maxChars = 11;
    final visible = chars.length > maxChars
        ? [...chars.take(maxChars - 1), '…']
        : chars;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final ch in visible)
          Text(
            ch,
            style: TextStyle(
              fontSize: 8.4,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
      ],
    );
  }
}
