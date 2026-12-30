import 'package:flutter_test/flutter_test.dart';
import 'package:light_novel_reader/ui/theme/app_theme.dart';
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
}
