import 'package:material_ui/material_ui.dart';

class ReaderPageBlock {
  const ReaderPageBlock.header({
    required this.volumeName,
    required this.chapterTitle,
  }) : isHeader = true,
       isImage = false,
       text = '';

  const ReaderPageBlock.text(this.text)
    : isHeader = false,
      isImage = false,
      volumeName = '',
      chapterTitle = '';

  const ReaderPageBlock.image(this.text)
    : isHeader = false,
      isImage = true,
      volumeName = '',
      chapterTitle = '';

  final bool isHeader;
  final bool isImage;
  final String text;
  final String volumeName;
  final String chapterTitle;
}

class ReaderPageSlice {
  const ReaderPageSlice(this.blocks);
  final List<ReaderPageBlock> blocks;
}

/// Pure Flutter `TextPainter`-based paginator that splits a chapter's paragraphs
/// and illustrations into exact viewport-sized pages for horizontal / tap page-turning.
class ReaderPaginator {
  static final RegExp _imgRegex = RegExp(r'^\[IMG:(.+)\]$');

  static List<ReaderPageSlice> paginate({
    required String volumeName,
    required String chapterTitle,
    required List<String> paragraphs,
    required TextStyle bodyStyle,
    required TextStyle titleStyle,
    TextStyle? volumeStyle,
    required double paragraphSpacing,
    required bool firstLineIndent,
    required double maxWidth,
    required double maxHeight,
    TextScaler textScaler = TextScaler.noScaling,
  }) {
    if (maxWidth <= 40 || maxHeight <= 60) {
      return [
        ReaderPageSlice([
          if (chapterTitle.isNotEmpty)
            ReaderPageBlock.header(
              volumeName: volumeName,
              chapterTitle: chapterTitle,
            ),
          for (final p in paragraphs)
            _imgRegex.hasMatch(p)
                ? ReaderPageBlock.image(_imgRegex.firstMatch(p)!.group(1)!)
                : ReaderPageBlock.text(_formatPara(p, firstLineIndent)),
        ]),
      ];
    }

    // Reserve a small bottom safety margin so CJK glyph descenders and
    // subpixel rounding across multiple paragraphs never clip the last line.
    final effectiveMaxHeight = (maxHeight - 14.0).clamp(60.0, maxHeight);
    final pages = <ReaderPageSlice>[];
    var currentBlocks = <ReaderPageBlock>[];
    var usedHeight = 0.0;

    void flushPage() {
      if (currentBlocks.isNotEmpty) {
        pages.add(ReaderPageSlice(List<ReaderPageBlock>.from(currentBlocks)));
        currentBlocks = [];
        usedHeight = 0.0;
      }
    }

    double measureTextHeight(String text, TextStyle style) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout(maxWidth: maxWidth);
      final h = tp.height;
      tp.dispose();
      return h;
    }

    if (chapterTitle.isNotEmpty) {
      final volH = volumeName.isNotEmpty
          ? measureTextHeight(
                volumeName,
                volumeStyle ?? const TextStyle(fontSize: 12),
              ) +
              4.0
          : 0.0;
      final headerHeight =
          measureTextHeight(chapterTitle, titleStyle) + volH + 22.0;
      currentBlocks.add(
        ReaderPageBlock.header(
          volumeName: volumeName,
          chapterTitle: chapterTitle,
        ),
      );
      usedHeight += headerHeight;
    }

    for (final raw in paragraphs) {
      final imgMatch = _imgRegex.firstMatch(raw);
      if (imgMatch != null) {
        final token = imgMatch.group(1)!;
        // Put illustrations on their own clean page if current page already has content.
        if (currentBlocks.isNotEmpty && usedHeight > effectiveMaxHeight * 0.35) {
          flushPage();
        }
        currentBlocks.add(ReaderPageBlock.image(token));
        flushPage();
        continue;
      }

      var remaining = _formatPara(raw, firstLineIndent);
      while (remaining.isNotEmpty) {
        final avail = effectiveMaxHeight - usedHeight;
        final fullHeight = measureTextHeight(remaining, bodyStyle);

        if (fullHeight + paragraphSpacing + 1.0 <= avail) {
          currentBlocks.add(ReaderPageBlock.text(remaining));
          usedHeight += fullHeight + paragraphSpacing + 1.0;
          remaining = '';
          break;
        }

        // If very little vertical space remains, move paragraph to next page first.
        final scaledFontSize = textScaler.scale(bodyStyle.fontSize ?? 18.0);
        final singleLineHeight = scaledFontSize * (bodyStyle.height ?? 1.7);
        if (avail < singleLineHeight * 1.15 && currentBlocks.isNotEmpty) {
          flushPage();
          continue;
        }

        // Split long paragraph at exact line boundary that fits in `avail`.
        final tp = TextPainter(
          text: TextSpan(text: remaining, style: bodyStyle),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout(maxWidth: maxWidth);
        final lines = tp.computeLineMetrics();
        var fitHeight = 0.0;
        var fitLineCount = 0;
        for (final line in lines) {
          if (fitHeight + line.height + 1.0 > avail) break;
          fitHeight += line.height;
          fitLineCount++;
        }

        if (fitLineCount == 0) {
          tp.dispose();
          if (currentBlocks.isNotEmpty) {
            flushPage();
            continue;
          }
          // Safety fallback: force at least 1 line so we never loop infinitely.
          currentBlocks.add(ReaderPageBlock.text(remaining));
          flushPage();
          break;
        }

        if (fitLineCount >= lines.length) {
          tp.dispose();
          currentBlocks.add(ReaderPageBlock.text(remaining));
          flushPage();
          break;
        }

        final cutoffY = fitHeight - 1.0;
        final pos = tp.getPositionForOffset(Offset(maxWidth, cutoffY));
        var cutOffset = pos.offset.clamp(1, remaining.length);
        // Avoid splitting inside a UTF-16 surrogate pair.
        if (cutOffset < remaining.length &&
            remaining.codeUnitAt(cutOffset) >= 0xDC00 &&
            remaining.codeUnitAt(cutOffset) <= 0xDFFF) {
          cutOffset = (cutOffset - 1).clamp(1, remaining.length);
        }
        tp.dispose();

        final head = remaining.substring(0, cutOffset).trimRight();
        final tail = remaining.substring(cutOffset).trimLeft();
        if (head.isNotEmpty) {
          currentBlocks.add(ReaderPageBlock.text(head));
        }
        flushPage();
        remaining = tail;
      }
    }

    flushPage();
    if (pages.isEmpty) {
      pages.add(const ReaderPageSlice([ReaderPageBlock.text('本章暂无正文内容。')]));
    }
    return pages;
  }

  static String _formatPara(String raw, bool firstLineIndent) {
    final trimmed = raw.trim();
    if (!firstLineIndent || trimmed.isEmpty) return trimmed;
    if (trimmed.startsWith('　')) return trimmed;
    return '　　$trimmed';
  }
}
