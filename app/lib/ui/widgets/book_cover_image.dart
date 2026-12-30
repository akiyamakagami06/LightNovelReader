import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../data/source/book_source_engine.dart';
import '../theme/app_theme.dart';

/// Unified cover image widget that loads local covers from disk and remote covers
/// through [BookSourceEngine] (bringing Cookie/User-Agent/Referer + retry + Caches).
class BookCoverImage extends StatefulWidget {
  const BookCoverImage({
    super.key,
    required this.coverUrl,
    required this.title,
    this.author = '',
    this.sourceId,
    this.isLocal = false,
    this.compact = false,
    this.borderRadius = 8,
    this.sourceEngine,
  });

  final String coverUrl;
  final String title;
  final String author;
  final String? sourceId;
  final bool isLocal;
  final bool compact;
  final double borderRadius;
  final BookSourceEngine? sourceEngine;

  @override
  State<BookCoverImage> createState() => _BookCoverImageState();
}

class _BookCoverImageState extends State<BookCoverImage> {
  /// Bounded in-memory cache of recently decoded remote cover bytes so rapid
  /// 3D shelf swiping renders covers synchronously on frame 0 without flashing.
  static final Map<String, Uint8List> _memoryCache = <String, Uint8List>{};
  static const int _maxMemoryCacheEntries = 48;

  Future<Uint8List?>? _remoteFuture;

  static void _putMemoryCache(String key, Uint8List bytes) {
    _memoryCache.remove(key);
    _memoryCache[key] = bytes;
    while (_memoryCache.length > _maxMemoryCacheEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  @override
  void initState() {
    super.initState();
    _initFuture();
  }

  @override
  void didUpdateWidget(covariant BookCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverUrl != widget.coverUrl ||
        oldWidget.sourceId != widget.sourceId) {
      _initFuture();
    }
  }

  void _initFuture() {
    final url = widget.coverUrl;
    if ((url.startsWith('http://') || url.startsWith('https://')) &&
        widget.sourceEngine != null) {
      if (_memoryCache.containsKey(url)) {
        _remoteFuture = null;
        return;
      }
      _remoteFuture = widget.sourceEngine!
          .fetchIllustrationBytes(url, sourceId: widget.sourceId)
          .then((bytes) {
            if (bytes != null && bytes.isNotEmpty) {
              _putMemoryCache(url, bytes);
            }
            return bytes;
          });
    } else {
      _remoteFuture = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.coverUrl;
    final isNetwork = url.startsWith('http://') || url.startsWith('https://');
    final isLocalFile = !isNetwork && url.isNotEmpty && File(url).existsSync();

    Widget child;
    final cachedBytes = isNetwork ? _memoryCache[url] : null;
    if (cachedBytes != null && cachedBytes.isNotEmpty) {
      child = Image.memory(
        cachedBytes,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallback(context),
      );
    } else if (isNetwork && _remoteFuture != null) {
      child = FutureBuilder<Uint8List?>(
        future: _remoteFuture,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes != null && bytes.isNotEmpty) {
            return Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _fallback(context),
            );
          }
          return _fallback(context);
        },
      );
    } else if (isNetwork) {
      child = Image.network(
        url,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        headers: const {'Referer': 'https://www.wenku8.net/'},
        errorBuilder: (_, _, _) => _fallback(context),
      );
    } else if (isLocalFile) {
      child = Image.file(
        File(url),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallback(context),
      );
    } else {
      child = _fallback(context);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: child,
    );
  }

  /// Refined editorial bunko/monograph placeholder instead of flat pastel blocks.
  Widget _fallback(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paperBg = isDark ? const Color(0xFF232220) : const Color(0xFFF9F7F2);
    final frameColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.12);
    final inkColor = isDark ? const Color(0xFFEAE5DC) : const Color(0xFF23201C);

    return Container(
      color: paperBg,
      padding: EdgeInsets.all(widget.compact ? 4 : 8),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: frameColor, width: 0.8),
        ),
        padding: EdgeInsets.all(widget.compact ? 4 : 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.compact)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.isLocal ? 'LOCAL' : 'ARCHIVE',
                    style: TextStyle(
                      fontSize: 7.5,
                      letterSpacing: 1.3,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.75),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.title,
                  maxLines: widget.compact ? 2 : 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: widget.compact ? 8.5 : 11.5,
                    fontWeight: FontWeight.w700,
                    color: inkColor,
                    height: 1.35,
                  ),
                ),
              ),
            ),
            if (!widget.compact)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(height: 0.6, color: frameColor),
                  const SizedBox(height: 4),
                  Text(
                    widget.author.isNotEmpty ? widget.author : 'LIGHT NOVEL',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 8.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Museum-grade archival book jacket frame inspired by Wenku8_Flutter:
/// crisp white/charcoal paper jacket, optional `NO.001` & catalog code,
/// thin hairline framing around the cover art, and realistic soft shadow.
class GalleryBookCover extends StatelessWidget {
  const GalleryBookCover({
    super.key,
    required this.coverUrl,
    required this.title,
    this.author = '',
    this.sourceId,
    this.isLocal = false,
    this.indexNumber,
    this.catalogCode,
    this.compact = false,
    this.showJacketFrame = true,
    this.sourceEngine,
  });

  final String coverUrl;
  final String title;
  final String author;
  final String? sourceId;
  final bool isLocal;
  final int? indexNumber;
  final String? catalogCode;
  final bool compact;
  final bool showJacketFrame;
  final BookSourceEngine? sourceEngine;

  static String formatCatalogCode(
    String bookId,
    bool isLocal,
    int index, {
    String localPath = '',
  }) {
    if (isLocal) {
      return 'LOC-${(index + 1).toString().padLeft(3, '0')}';
    }
    // Extract the actual Wenku8 / source numeric ID from URL or bookId suffix,
    // explicitly ignoring the "8" inside source prefix "wenku8_web".
    final candidates = [localPath, bookId];
    for (final raw in candidates) {
      if (raw.isEmpty) continue;
      final urlMatch = RegExp(
        r'(?:/book/|aid=|/novel/\d+/)(\d+)',
        caseSensitive: false,
      ).firstMatch(raw);
      if (urlMatch != null) {
        return 'WK-${urlMatch.group(1)!.padLeft(5, '0')}';
      }
    }
    final colonIdx = bookId.indexOf(':');
    final tail = colonIdx >= 0 ? bookId.substring(colonIdx + 1) : bookId;
    final tailDigits = RegExp(r'(\d+)').allMatches(tail).lastOrNull?.group(1);
    if (tailDigits != null && tailDigits.isNotEmpty) {
      return 'WK-${tailDigits.padLeft(5, '0')}';
    }
    return 'LN-${(index + 1).toString().padLeft(4, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;

    final jacketColor = isDark
        ? const Color(0xFF22211F)
        : const Color(0xFFFCFBF8);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);

    final innerArt = Stack(
      fit: StackFit.expand,
      children: [
        BookCoverImage(
          coverUrl: coverUrl,
          title: title,
          author: author,
          sourceId: sourceId,
          isLocal: isLocal,
          compact: compact,
          borderRadius: showJacketFrame ? 3 : 8,
          sourceEngine: sourceEngine,
        ),
        // Subtle tactile spine crease along the left edge
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: compact ? 6 : 9,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.16),
                    Colors.white.withValues(alpha: 0.14),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (!showJacketFrame || compact) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(compact ? 6 : 9),
          border: Border.all(color: borderColor, width: 0.7),
          boxShadow: [
            BoxShadow(
              color: tokens.coverShadowColor,
              blurRadius: compact ? 8 : 14,
              offset: Offset(0, compact ? 3 : 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(compact ? 6 : 9),
          child: innerArt,
        ),
      );
    }

    final noLabel = indexNumber != null
        ? 'NO.${indexNumber.toString().padLeft(3, '0')}'
        : null;

    return Container(
      decoration: BoxDecoration(
        color: jacketColor,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: borderColor, width: 0.9),
        boxShadow: [
          BoxShadow(
            color: tokens.coverShadowColor,
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(7, 6, 7, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (noLabel != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                noLabel,
                style: TextStyle(
                  fontSize: 8.5,
                  letterSpacing: 0.9,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant.withValues(alpha: 0.78),
                ),
              ),
            ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: borderColor.withValues(alpha: 0.7),
                  width: 0.6,
                ),
              ),
              child: innerArt,
            ),
          ),
          if (catalogCode != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  catalogCode!,
                  style: TextStyle(
                    fontSize: 7.5,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
