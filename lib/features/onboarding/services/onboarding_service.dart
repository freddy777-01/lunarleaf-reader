import 'package:flutter/widgets.dart';

import '../../../core/database/database.dart';

/// Tracks first-launch onboarding state persisted in SQLite `settings`.
class OnboardingService {
  const OnboardingService(this._db);

  static const String appTourSeenKey = 'onboarding_app_tour_seen_v1';
  static const String readerGuideSeenKey = 'onboarding_reader_guide_seen_v1';
  static const String sampleBookSeededKey = 'onboarding_sample_book_seeded_v1';

  final AppDatabase? _db;

  Future<bool> hasSeenAppTour() async {
    return (await _db?.settings.getBool(appTourSeenKey)) ?? false;
  }

  Future<void> markAppTourSeen() async {
    await _db?.settings.setBool(appTourSeenKey, true);
  }

  Future<bool> hasSeenReaderGuide() async {
    return (await _db?.settings.getBool(readerGuideSeenKey)) ?? false;
  }

  Future<void> markReaderGuideSeen() async {
    await _db?.settings.setBool(readerGuideSeenKey, true);
  }

  Future<bool> hasSeededSampleBook() async {
    return (await _db?.settings.getBool(sampleBookSeededKey)) ?? false;
  }

  Future<void> markSampleBookSeeded() async {
    await _db?.settings.setBool(sampleBookSeededKey, true);
  }
}

/// Propagates whether first-launch automatic onboarding overlays (App Tour and
/// First-Open Reader Tap-Zone Guide) should auto-trigger on a fresh install.
class OnboardingScope extends InheritedWidget {
  const OnboardingScope({
    super.key,
    required this.autoTriggerFirstLaunch,
    required super.child,
  });

  final bool autoTriggerFirstLaunch;

  static bool shouldAutoTrigger(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<OnboardingScope>()
            ?.autoTriggerFirstLaunch ??
        false;
  }

  @override
  bool updateShouldNotify(covariant OnboardingScope oldWidget) =>
      autoTriggerFirstLaunch != oldWidget.autoTriggerFirstLaunch;
}
