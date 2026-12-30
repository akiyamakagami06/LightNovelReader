import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Scrubs noisy Wenku8 action links (`[推一下!]`, `[举报/报错]`, etc.) and duplicate
/// book-title strings from legacy cached/parsed author fields.
String cleanBookAuthor(String rawAuthor, [String bookTitle = '']) {
  var cleaned = rawAuthor
      .replaceAll(
        RegExp(r'\[(?:推一下!?|举报/报错|投推荐票|加入书架|收藏本书|错误举报)\]'),
        '',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (bookTitle.isNotEmpty && cleaned == bookTitle.trim()) {
    return '';
  }
  return cleaned;
}

/// Consistent original Serif AppBar title with Monet accent dot across all pages.
class SerifPageTitle extends StatelessWidget {
  const SerifPageTitle(this.title, {super.key, this.fontSize = 21});

  final String title;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: cs.primary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 9),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'SourceHanSerif',
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
      ],
    );
  }
}

/// Original Kinfolk-inspired Serif section header with subtle accent bar & hairline.
class EditorialSectionHeader extends StatelessWidget {
  const EditorialSectionHeader({
    super.key,
    required this.index,
    required this.englishLabel,
    required this.title,
    this.subtitle,
  });

  final String index;
  final String englishLabel;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 3,
              height: 16,
              decoration: BoxDecoration(
                color: cs.primary,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(width: 9),
            Text(
              title,
              style: TextStyle(
                fontFamily: 'SourceHanSerif',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                height: 0.7,
                color: cs.outlineVariant.withValues(alpha: 0.65),
              ),
            ),
          ],
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// Soft circular back button matching the editorial appearance page.
class EditorialBackButton extends StatelessWidget {
  const EditorialBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Material(
        color: tokens.cardSurface.withValues(alpha: 0.85),
        shape: CircleBorder(
          side: BorderSide(
            color: tokens.cardBorderColor.withValues(alpha: 0.65),
            width: 0.8,
          ),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed ?? () => Navigator.of(context).maybePop(),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              Icons.chevron_left_rounded,
              size: 24,
              color: cs.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean, grid-free soft ambient backdrop for main pages & settings
/// (replaces the drafting grid paper with a serene, understated top light wash).
class EditorialGridBackground extends StatelessWidget {
  const EditorialGridBackground({
    super.key,
    required this.child,
    this.gridSpacing = 44,
  });

  final Widget child;
  final double gridSpacing;

  @override
  Widget build(BuildContext context) {
    final tokens = AppThemeTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: const Alignment(0, 0.45),
          colors: [
            tokens.heroGlowStart.withValues(alpha: 0.35),
            tokens.pageBackground,
          ],
        ),
      ),
      child: child,
    );
  }
}
