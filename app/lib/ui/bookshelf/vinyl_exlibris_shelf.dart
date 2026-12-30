import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/source/book_source_engine.dart';
import '../settings/haptics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/book_cover_image.dart';
import '../widgets/editorial_widgets.dart';

/// Signature collector mode: "黑胶书票" (Vinyl Record Sleeve + Ex Libris Bookplate).
/// Each light novel is displayed as a tactile collector's album sleeve with a
/// matte-black vinyl record smoothly sliding out when focused, paired with an
/// archival Ex Libris bookplate card below.
class VinylExLibrisShelf extends StatefulWidget {
  const VinylExLibrisShelf({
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
  State<VinylExLibrisShelf> createState() => _VinylExLibrisShelfState();
}

class _VinylExLibrisShelfState extends State<VinylExLibrisShelf> {
  late final PageController _controller;
  double _page = 0;
  int _lastHapticIndex = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: 0.84)
      ..addListener(() {
        if (!mounted) return;
        final next = _controller.page ?? 0;
        final rounded = next.round();
        if (rounded != _lastHapticIndex) {
          _lastHapticIndex = rounded;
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

  @override
  Widget build(BuildContext context) {
    final total = widget.items.length;
    final activeIndex = _page.round().clamp(0, total - 1);
    final active = widget.items[activeIndex];
    final cs = Theme.of(context).colorScheme;
    final tokens = AppThemeTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final catalogCode = GalleryBookCover.formatCatalogCode(
      active.book.id,
      active.book.isLocal,
      activeIndex,
      localPath: active.book.localPath,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        SizedBox(
          height: 256,
          child: PageView.builder(
            controller: _controller,
            clipBehavior: Clip.none,
            itemCount: total,
            itemBuilder: (context, index) {
              final item = widget.items[index];
              final delta = (index - _page).clamp(-1.5, 1.5);
              final absDelta = delta.abs();
              final focus = (1.0 - absDelta).clamp(0.0, 1.0);
              final scale = 0.90 + focus * 0.10;
              // Vinyl slides out smoothly on focus & gently rotates
              final vinylSlide = 26.0 + focus * 46.0;
              final vinylAngle = -delta * 0.85;

              return Center(
                child: Transform.scale(
                  scale: scale,
                  child: GestureDetector(
                    onTap: () {
                      AppHaptics.button();
                      if (index == activeIndex) {
                        widget.onOpenDetail(item);
                      } else {
                        _controller.animateToPage(
                          index,
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                    onLongPress: () {
                      AppHaptics.longPress();
                      widget.onDelete(item);
                    },
                    child: SizedBox(
                      width: 268,
                      height: 224,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.centerLeft,
                        children: [
                          // Peeking Vinyl Disc on the right
                          Positioned(
                            left: 52 + vinylSlide,
                            child: Transform.rotate(
                              angle: vinylAngle,
                              child: _VinylDisc(
                                size: 194,
                                labelColor: cs.primary,
                                labelText:
                                    'SIDE A\n${(index + 1).toString().padLeft(2, '0')}',
                              ),
                            ),
                          ),
                          // Archival Record Sleeve on the left
                          SizedBox(
                            width: 176,
                            height: 218,
                            child: GalleryBookCover(
                              coverUrl: item.book.coverUrl,
                              title: item.book.title,
                              author: item.book.author,
                              sourceId: item.book.sourceId,
                              isLocal: item.book.isLocal,
                              indexNumber: index + 1,
                              catalogCode: GalleryBookCover.formatCatalogCode(
                                item.book.id,
                                item.book.isLocal,
                                index,
                                localPath: item.book.localPath,
                              ),
                              sourceEngine: widget.sourceEngine,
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
        const SizedBox(height: 16),

        // Ex Libris Bookplate Card (藏书票)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.cardBorderColor.withValues(alpha: 0.95),
              ),
              boxShadow: [
                BoxShadow(
                  color: tokens.cardShadowColor,
                  blurRadius: tokens.cardShadowBlur,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: cs.outlineVariant.withValues(
                    alpha: isDark ? 0.45 : 0.65,
                  ),
                  width: 0.8,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'EX LIBRIS · 藏书票',
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.6,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '$catalogCode  ·  ${(activeIndex + 1).toString().padLeft(2, '0')}/${total.toString().padLeft(2, '0')}',
                        style: TextStyle(
                          fontSize: 10.5,
                          letterSpacing: 0.9,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    active.book.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Builder(
                    builder: (context) {
                      final author = cleanBookAuthor(
                        active.book.author,
                        active.book.title,
                      );
                      return Text(
                        active.progress?.chapterTitle.isNotEmpty == true
                            ? '上次停在 · ${active.progress!.chapterTitle}'
                            : '${author.isNotEmpty ? '$author · ' : ''}共 ${active.chapterCount} 章',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            AppHaptics.button();
                            widget.onOpen(active);
                          },
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: Text(
                            active.progress != null ? '继续播放阅读' : '开始阅读',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          AppHaptics.button();
                          widget.onOpenDetail(active);
                        },
                        child: const Text('目录'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VinylDisc extends StatelessWidget {
  const _VinylDisc({
    required this.size,
    required this.labelColor,
    required this.labelText,
  });

  final double size;
  final Color labelColor;
  final String labelText;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 16,
            offset: const Offset(4, 6),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _VinylDiscPainter(labelColor: labelColor),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(
              labelText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 7,
                height: 1.15,
                letterSpacing: 0.8,
                fontWeight: FontWeight.w700,
                color: Colors.white70,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VinylDiscPainter extends CustomPainter {
  const _VinylDiscPainter({required this.labelColor});

  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Matte black vinyl base
    final discPaint = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFF28282B), Color(0xFF141416), Color(0xFF1E1E22)],
        stops: [0.0, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, discPaint);

    // Subtle specular sheen sweep
    final sheenPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.09),
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.06),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.18, 0.36, 0.68, 1.0],
        transform: const GradientRotation(-math.pi / 4),
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, sheenPaint);

    // Fine concentric vinyl grooves
    final groovePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    for (var r = radius * 0.42; r < radius * 0.94; r += 5.5) {
      canvas.drawCircle(center, r, groovePaint);
    }

    // Center Monet-tinted record label
    final labelRadius = radius * 0.34;
    canvas.drawCircle(center, labelRadius, Paint()..color = labelColor);
    canvas.drawCircle(
      center,
      labelRadius - 3,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // Center spindle hole
    canvas.drawCircle(center, 4.2, Paint()..color = const Color(0xFF111113));
  }

  @override
  bool shouldRepaint(covariant _VinylDiscPainter oldDelegate) =>
      oldDelegate.labelColor != labelColor;
}
