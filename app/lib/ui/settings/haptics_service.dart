import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueNotifier, defaultTargetPlatform;
import 'package:flutter/services.dart';

import '../../data/db/app_database.dart';

enum HapticStrength {
  light(id: 'light', label: '轻', durationMs: 12, amplitude: 65),
  standard(id: 'standard', label: '标准', durationMs: 22, amplitude: 140),
  strong(id: 'strong', label: '强', durationMs: 36, amplitude: 230);

  const HapticStrength({
    required this.id,
    required this.label,
    required this.durationMs,
    required this.amplitude,
  });

  final String id;
  final String label;
  final int durationMs;
  final int amplitude;

  static HapticStrength fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => standard);
}

enum RefreshRatePreference {
  autoHigh(id: 'autoHigh', label: '自动高刷', targetHz: -1),
  system(id: 'system', label: '系统调度', targetHz: 0),
  hz60(id: 'hz60', label: '60 Hz', targetHz: 60),
  hz90(id: 'hz90', label: '90 Hz', targetHz: 90),
  hz120(id: 'hz120', label: '120 Hz', targetHz: 120);

  const RefreshRatePreference({
    required this.id,
    required this.label,
    required this.targetHz,
  });

  final String id;
  final String label;
  final double targetHz;

  static RefreshRatePreference fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => autoHigh);
}

enum HapticCategory {
  buttons(key: 'buttons', title: '按钮与选择', subtitle: '点按按钮与切换选项', defaultOn: true),
  shelfScroll(key: 'shelfScroll', title: '书架滑动', subtitle: '滑动书架时经过每一本书', defaultOn: true),
  pageTurn(key: 'pageTurn', title: '阅读翻页', subtitle: '翻页与切换章节', defaultOn: false),
  slider(key: 'slider', title: '拖动刻度', subtitle: '调整滑杆、进度与数值', defaultOn: true),
  longPress(key: 'longPress', title: '长按', subtitle: '长按打开菜单或删除书籍', defaultOn: true),
  boundary(key: 'boundary', title: '边界提示', subtitle: '滑动到尽头或达到调整上限', defaultOn: true),
  result(key: 'result', title: '结果提示', subtitle: '操作完成、警告与失败', defaultOn: true);

  const HapticCategory({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.defaultOn,
  });

  final String key;
  final String title;
  final String subtitle;
  final bool defaultOn;
}

class HapticMotionSettings {
  const HapticMotionSettings({
    this.refreshRate = RefreshRatePreference.autoHigh,
    this.lowPerformanceMode = false,
    this.glassBlur = 8.0,
    this.glassOpacity = 0.87,
    this.reduceMotion = false,
    this.sakuraTapEffect = true,
    this.enabled = true,
    this.strength = HapticStrength.standard,
    this.onButtons = true,
    this.onShelfScroll = true,
    this.onPageTurn = false,
    this.onSlider = true,
    this.onLongPress = true,
    this.onBoundary = true,
    this.onResult = true,
    this.categoryStrengths = const {},
  });

  final RefreshRatePreference refreshRate;
  final bool lowPerformanceMode;
  final double glassBlur;
  final double glassOpacity;
  final bool reduceMotion;
  final bool sakuraTapEffect;
  final bool enabled;
  final HapticStrength strength;
  final bool onButtons;
  final bool onShelfScroll;
  final bool onPageTurn;
  final bool onSlider;
  final bool onLongPress;
  final bool onBoundary;
  final bool onResult;
  final Map<HapticCategory, HapticStrength> categoryStrengths;

  bool isCategoryEnabled(HapticCategory c) => switch (c) {
    HapticCategory.buttons => onButtons,
    HapticCategory.shelfScroll => onShelfScroll,
    HapticCategory.pageTurn => onPageTurn,
    HapticCategory.slider => onSlider,
    HapticCategory.longPress => onLongPress,
    HapticCategory.boundary => onBoundary,
    HapticCategory.result => onResult,
  };

  HapticStrength strengthFor(HapticCategory c) =>
      categoryStrengths[c] ?? strength;

  HapticMotionSettings withCategoryEnabled(HapticCategory c, bool value) =>
      switch (c) {
        HapticCategory.buttons => copyWith(onButtons: value),
        HapticCategory.shelfScroll => copyWith(onShelfScroll: value),
        HapticCategory.pageTurn => copyWith(onPageTurn: value),
        HapticCategory.slider => copyWith(onSlider: value),
        HapticCategory.longPress => copyWith(onLongPress: value),
        HapticCategory.boundary => copyWith(onBoundary: value),
        HapticCategory.result => copyWith(onResult: value),
      };

  HapticMotionSettings withCategoryStrength(
    HapticCategory c,
    HapticStrength s,
  ) {
    final next = Map<HapticCategory, HapticStrength>.from(categoryStrengths);
    next[c] = s;
    return copyWith(categoryStrengths: next);
  }

  HapticMotionSettings copyWith({
    RefreshRatePreference? refreshRate,
    bool? lowPerformanceMode,
    double? glassBlur,
    double? glassOpacity,
    bool? reduceMotion,
    bool? sakuraTapEffect,
    bool? enabled,
    HapticStrength? strength,
    bool? onButtons,
    bool? onShelfScroll,
    bool? onPageTurn,
    bool? onSlider,
    bool? onLongPress,
    bool? onBoundary,
    bool? onResult,
    Map<HapticCategory, HapticStrength>? categoryStrengths,
  }) => HapticMotionSettings(
    refreshRate: refreshRate ?? this.refreshRate,
    lowPerformanceMode: lowPerformanceMode ?? this.lowPerformanceMode,
    glassBlur: glassBlur ?? this.glassBlur,
    glassOpacity: glassOpacity ?? this.glassOpacity,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    sakuraTapEffect: sakuraTapEffect ?? this.sakuraTapEffect,
    enabled: enabled ?? this.enabled,
    strength: strength ?? this.strength,
    onButtons: onButtons ?? this.onButtons,
    onShelfScroll: onShelfScroll ?? this.onShelfScroll,
    onPageTurn: onPageTurn ?? this.onPageTurn,
    onSlider: onSlider ?? this.onSlider,
    onLongPress: onLongPress ?? this.onLongPress,
    onBoundary: onBoundary ?? this.onBoundary,
    onResult: onResult ?? this.onResult,
    categoryStrengths: categoryStrengths ?? this.categoryStrengths,
  );

  static Future<HapticMotionSettings> load(AppDatabase db) async {
    Future<bool> flag(String k, bool fallback) async {
      final raw = await db.getSetting(k);
      if (raw == null) return fallback;
      return raw == 'true';
    }

    final blur = double.tryParse(await db.getSetting('effects.glassBlur') ?? '');
    final opacity =
        double.tryParse(await db.getSetting('effects.glassOpacity') ?? '');
    final catStrengths = <HapticCategory, HapticStrength>{};
    for (final c in HapticCategory.values) {
      final raw = await db.getSetting('haptics.str.${c.key}');
      if (raw != null && raw.isNotEmpty) {
        catStrengths[c] = HapticStrength.fromId(raw);
      }
    }

    return HapticMotionSettings(
      refreshRate: RefreshRatePreference.fromId(
        await db.getSetting('effects.refreshRate'),
      ),
      lowPerformanceMode: await flag('effects.lowPerformance', false),
      glassBlur: (blur ?? 8.0).clamp(0.0, 20.0),
      glassOpacity: (opacity ?? 0.87).clamp(0.5, 1.0),
      reduceMotion: await flag('effects.reduceMotion', false),
      sakuraTapEffect: await flag('effects.sakuraTap', true),
      enabled: await flag('haptics.enabled', true),
      strength: HapticStrength.fromId(await db.getSetting('haptics.strength')),
      onButtons: await flag('haptics.onButtons', true),
      onShelfScroll: await flag('haptics.onShelfScroll', true),
      onPageTurn: await flag('haptics.onPageTurn', false),
      onSlider: await flag('haptics.onSlider', true),
      onLongPress: await flag('haptics.onLongPress', true),
      onBoundary: await flag('haptics.onBoundary', true),
      onResult: await flag('haptics.onResult', true),
      categoryStrengths: catStrengths,
    );
  }

  Future<void> save(AppDatabase db) async {
    await db.setSetting('effects.refreshRate', refreshRate.id);
    await db.setSetting(
      'effects.lowPerformance',
      lowPerformanceMode ? 'true' : 'false',
    );
    await db.setSetting('effects.glassBlur', glassBlur.toStringAsFixed(1));
    await db.setSetting('effects.glassOpacity', glassOpacity.toStringAsFixed(2));
    await db.setSetting('effects.reduceMotion', reduceMotion ? 'true' : 'false');
    await db.setSetting(
      'effects.sakuraTap',
      sakuraTapEffect ? 'true' : 'false',
    );
    await db.setSetting('haptics.enabled', enabled ? 'true' : 'false');
    await db.setSetting('haptics.strength', strength.id);
    await db.setSetting('haptics.onButtons', onButtons ? 'true' : 'false');
    await db.setSetting('haptics.onShelfScroll', onShelfScroll ? 'true' : 'false');
    await db.setSetting('haptics.onPageTurn', onPageTurn ? 'true' : 'false');
    await db.setSetting('haptics.onSlider', onSlider ? 'true' : 'false');
    await db.setSetting('haptics.onLongPress', onLongPress ? 'true' : 'false');
    await db.setSetting('haptics.onBoundary', onBoundary ? 'true' : 'false');
    await db.setSetting('haptics.onResult', onResult ? 'true' : 'false');
    for (final entry in categoryStrengths.entries) {
      await db.setSetting('haptics.str.${entry.key.key}', entry.value.id);
    }
  }
}

class DisplayRefreshInfo {
  const DisplayRefreshInfo({
    required this.currentHz,
    required this.maxHz,
    required this.requestedHz,
  });

  final double currentHz;
  final double maxHz;
  final double requestedHz;
}

/// Global haptics, glass-effect, and refresh-rate coordinator.
/// Uses native Android `VibrationEffect` (real amplitude control) on Android,
/// with automatic `HapticFeedback` fallback on iOS/desktop.
class AppHaptics {
  AppHaptics._();

  static const MethodChannel _channel = MethodChannel(
    'light_novel_reader/effects',
  );

  static final ValueNotifier<HapticMotionSettings> notifier =
      ValueNotifier<HapticMotionSettings>(const HapticMotionSettings());

  static HapticMotionSettings get current => notifier.value;

  static Future<void> load(AppDatabase db) async {
    final loaded = await HapticMotionSettings.load(db);
    notifier.value = loaded;
    await applyRefreshRate(loaded.refreshRate);
  }

  static Future<void> update(AppDatabase db, HapticMotionSettings next) async {
    final rateChanged = next.refreshRate != notifier.value.refreshRate;
    notifier.value = next;
    await next.save(db);
    if (rateChanged) {
      await applyRefreshRate(next.refreshRate);
    }
  }

  static Future<bool> hasAmplitudeControl() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('hasAmplitudeControl')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<DisplayRefreshInfo> getRefreshRateInfo() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return const DisplayRefreshInfo(
        currentHz: 60,
        maxHz: 60,
        requestedHz: 0,
      );
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getRefreshRateInfo',
      );
      if (raw != null) {
        return DisplayRefreshInfo(
          currentHz: (raw['currentHz'] as num?)?.toDouble() ?? 60,
          maxHz: (raw['maxHz'] as num?)?.toDouble() ?? 60,
          requestedHz: (raw['requestedHz'] as num?)?.toDouble() ?? 0,
        );
      }
    } catch (_) {}
    return const DisplayRefreshInfo(currentHz: 60, maxHz: 60, requestedHz: 0);
  }

  static Future<DisplayRefreshInfo> applyRefreshRate(
    RefreshRatePreference pref,
  ) async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return const DisplayRefreshInfo(currentHz: 60, maxHz: 60, requestedHz: 0);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'setPreferredRefreshRate',
        {'targetHz': pref.targetHz},
      );
      if (raw != null) {
        return DisplayRefreshInfo(
          currentHz: (raw['currentHz'] as num?)?.toDouble() ?? 60,
          maxHz: (raw['maxHz'] as num?)?.toDouble() ?? 60,
          requestedHz: (raw['requestedHz'] as num?)?.toDouble() ?? 0,
        );
      }
    } catch (_) {}
    return const DisplayRefreshInfo(currentHz: 60, maxHz: 60, requestedHz: 0);
  }

  static Future<void> triggerStrength(HapticStrength strength) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod<bool>('vibrate', {
          'durationMs': strength.durationMs,
          'amplitude': strength.amplitude,
        });
        return;
      } catch (_) {
        // Fallback below if channel unavailable (e.g. unit test)
      }
    }
    switch (strength) {
      case HapticStrength.light:
        await HapticFeedback.selectionClick();
      case HapticStrength.standard:
        await HapticFeedback.lightImpact();
      case HapticStrength.strong:
        await HapticFeedback.mediumImpact();
    }
  }

  static void trigger(HapticCategory category) {
    final cfg = current;
    if (!cfg.enabled || !cfg.isCategoryEnabled(category)) return;
    triggerStrength(cfg.strengthFor(category));
  }

  static void button() => trigger(HapticCategory.buttons);
  static void shelfScroll() => trigger(HapticCategory.shelfScroll);
  static void pageTurn() => trigger(HapticCategory.pageTurn);
  static void sliderTick() => trigger(HapticCategory.slider);
  static void longPress() => trigger(HapticCategory.longPress);
  static void boundary() => trigger(HapticCategory.boundary);
  static void result() => trigger(HapticCategory.result);
}
