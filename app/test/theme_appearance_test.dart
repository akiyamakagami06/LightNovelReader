import 'package:flutter_test/flutter_test.dart';
import 'package:light_novel_reader/ui/theme/app_theme.dart';
import 'package:light_novel_reader/ui/widgets/book_cover_image.dart';
import 'package:light_novel_reader/ui/widgets/editorial_widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('AppThemeSettings serializes and restores all fields accurately', () {
    const original = AppThemeSettings(
      visualStyle: AppVisualStyle.ambient,
      themeMode: ThemeMode.dark,
      colorMode: MonetColorMode.custom,
      presetId: 'yuanwei',
      customColorValue: 0xFF66548C,
    );

    final restored = AppThemeSettings.fromJson(original.toJson());
    expect(restored.visualStyle, AppVisualStyle.ambient);
    expect(restored.themeMode, ThemeMode.dark);
    expect(restored.colorMode, MonetColorMode.custom);
    expect(restored.presetId, 'yuanwei');
    expect(restored.customColorValue, 0xFF66548C);
    expect(restored.seedHex, '#66548C');
  });

  test('All 3 visual styles build valid Light and Dark themes with tokens', () {
    for (final style in AppVisualStyle.values) {
      for (final mode in MonetColorMode.values) {
        final cfg = AppThemeSettings(
          visualStyle: style,
          colorMode: mode,
          presetId: 'wusong',
        );
        for (final brightness in Brightness.values) {
          final theme = AppThemeController.buildTheme(cfg, brightness);
          final tokens = theme.extension<AppThemeTokens>();
          expect(tokens, isNotNull);
          expect(tokens!.visualStyle, style);
          expect(tokens.monetSwatches.length, 5);
          expect(theme.brightness, brightness);
        }
      }
    }
  });

  test('formatCatalogCode extracts real Wenku8 ID instead of source 8', () {
    expect(
      GalleryBookCover.formatCatalogCode(
        'wenku8_web:https://www.wenku8.net/book/692.htm',
        false,
        0,
        localPath: 'https://www.wenku8.net/book/692.htm',
      ),
      'WK-00692',
    );
    expect(
      GalleryBookCover.formatCatalogCode(
        'wenku8_web:2969',
        false,
        1,
      ),
      'WK-02969',
    );
    expect(
      GalleryBookCover.formatCatalogCode('local:abc', true, 2),
      'LOC-003',
    );
  });

  test('cleanBookAuthor strips Wenku8 action links and duplicate titles', () {
    expect(
      cleanBookAuthor('电波女与青春男[推一下!] [举报/报错]', '电波女与青春男'),
      '',
    );
    expect(
      cleanBookAuthor('入间人间 [推一下!] [举报/报错]', '电波女与青春男'),
      '入间人间',
    );
  });
}
