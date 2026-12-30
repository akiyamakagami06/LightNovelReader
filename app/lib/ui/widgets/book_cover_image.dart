import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../data/source/book_source_engine.dart';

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
    this.borderRadius = 12,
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
  Future<Uint8List?>? _remoteFuture;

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
      _remoteFuture = widget.sourceEngine!.fetchIllustrationBytes(
        url,
        sourceId: widget.sourceId,
      );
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
    if (isNetwork && _remoteFuture != null) {
      child = FutureBuilder<Uint8List?>(
        future: _remoteFuture,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes != null && bytes.isNotEmpty) {
            return Image.memory(
              bytes,
              fit: BoxFit.cover,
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
        headers: const {'Referer': 'https://www.wenku8.net/'},
        errorBuilder: (_, _, _) => _fallback(context),
      );
    } else if (isLocalFile) {
      child = Image.file(
        File(url),
        fit: BoxFit.cover,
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

  Widget _fallback(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer.withValues(alpha: 0.78),
            scheme.surfaceContainerHighest,
          ],
        ),
      ),
      padding: EdgeInsets.all(widget.compact ? 5 : 10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.compact)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                widget.isLocal ? '本地' : '在线',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ),
          Text(
            widget.title,
            maxLines: widget.compact ? 2 : 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: widget.compact ? 9 : 12,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
              height: 1.3,
            ),
          ),
          if (!widget.compact && widget.author.isNotEmpty)
            Text(
              widget.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
