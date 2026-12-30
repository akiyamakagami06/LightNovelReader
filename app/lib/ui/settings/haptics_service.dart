import 'package:flutter/services.dart';

import '../../data/db/app_database.dart';

enum HapticStrength {
  light(id: 'light', label: '轻'),
  standard(id: 'standard', label: '标准'),
  strong(id: 'strong', label: '强');

  const HapticStrength({required this.id, required this.label});

  final String id;
  final String label;

  static HapticStrength fromId(String? id) =>
      values.firstWhere((e) => e.id == id, orElse: () => standard);
}

class HapticMotionSettings {
  const HapticMotionSettings({
    this.reduceMotion = false,
    this.enabled = true,
    this.strength = HapticStrength.standard,
    this.onButtons = true,
    this.onShelfScroll = true,
    this.onPageTurn = false,
    this.onSlider = true,
  });

  final bool reduceMotion;
  final bool enabled;
  final HapticStrength strength;
  final bool onButtons;
  final bool onShelfScroll;
  final bool onPageTurn;
  final bool onSlider;

  HapticMotionSettings copyWith({
    bool? reduceMotion,
    bool? enabled,
    HapticStrength? strength,
    bool? onButtons,
    bool? onShelfScroll,
    bool? onPageTurn,
    bool? onSlider,
  }) => HapticMotionSettings(
    reduceMotion: reduceMotion ?? this.reduceMotion,
    enabled: enabled ?? this.enabled,
    strength: strength ?? this.strength,
    onButtons: onButtons ?? this.onButtons,
    onShelfScroll: onShelfScroll ?? this.onShelfScroll,
    onPageTurn: onPageTurn ?? this.onPageTurn,
    onSlider: onSlider ?? this.onSlider,
  );

  static Future<HapticMotionSettings> load(AppDatabase db) async {
    Future<bool> flag(String k, bool fallback) async {
      final raw = await db.getSetting(k);
      if (raw == null) return fallback;
      return raw == 'true';
    }

    return HapticMotionSettings(
      reduceMotion: await flag('effects.reduceMotion', false),
      enabled: await flag('haptics.enabled', true),
      strength: HapticStrength.fromId(await db.getSetting('haptics.strength')),
      onButtons: await flag('haptics.onButtons', true),
      onShelfScroll: await flag('haptics.onShelfScroll', true),
      onPageTurn: await flag('haptics.onPageTurn', false),
      onSlider: await flag('haptics.onSlider', true),
    );
  }

  Future<void> save(AppDatabase db) async {
    await db.setSetting('effects.reduceMotion', reduceMotion ? 'true' : 'false');
    await db.setSetting('haptics.enabled', enabled ? 'true' : 'false');
    await db.setSetting('haptics.strength', strength.id);
    await db.setSetting('haptics.onButtons', onButtons ? 'true' : 'false');
    await db.setSetting('haptics.onShelfScroll', onShelfScroll ? 'true' : 'false');
    await db.setSetting('haptics.onPageTurn', onPageTurn ? 'true' : 'false');
    await db.setSetting('haptics.onSlider', onSlider ? 'true' : 'false');
  }
}

/// Global lightweight haptics & reduced-motion coordinator backed by Flutter's
/// native `HapticFeedback` (works on both Android and iOS without extra plugins).
class AppHaptics {
  AppHaptics._();

  static HapticMotionSettings current = const HapticMotionSettings();

  static Future<void> load(AppDatabase db) async {
    current = await HapticMotionSettings.load(db);
  }

  static Future<void> update(AppDatabase db, HapticMotionSettings next) async {
    current = next;
    await next.save(db);
  }

  static Future<void> triggerStrength(HapticStrength strength) async {
    switch (strength) {
      case HapticStrength.light:
        await HapticFeedback.selectionClick();
      case HapticStrength.standard:
        await HapticFeedback.lightImpact();
      case HapticStrength.strong:
        await HapticFeedback.mediumImpact();
    }
  }

  static void button() {
    if (!current.enabled || !current.onButtons) return;
    triggerStrength(current.strength);
  }

  static void pageTurn() {
    if (!current.enabled || !current.onPageTurn) return;
    triggerStrength(current.strength);
  }

  static void shelfScroll() {
    if (!current.enabled || !current.onShelfScroll) return;
    HapticFeedback.selectionClick();
  }

  static void sliderTick() {
    if (!current.enabled || !current.onSlider) return;
    HapticFeedback.selectionClick();
  }
}
