import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:mobile_book_reader/app/app.dart';
import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/theme/theme.dart';
import 'package:mobile_book_reader/features/reader/models/reader_settings.dart';

void main() {
  sqfliteFfiInit();

  test('ThemeController separates built-in app accents and user custom themes with SQLite persistence', () async {
    final db = await AppDatabase.openInMemory(factory: databaseFactoryFfi);
    addTearDown(db.close);

    final controller = ThemeController(settingsRepository: db.settings);
    expect(controller.modeOption, AppThemeModeOption.system);
    expect(controller.flutterThemeMode, ThemeMode.system);
    expect(controller.effectiveAccentColor.toARGB32(), BrandPalette.moonGold.toARGB32());
    expect(controller.isUsingCustomTheme, isFalse);

    // Save & activate a user-created custom theme.
    final forest = CustomAppTheme(
      id: 'custom_forest',
      name: 'Forest Night',
      primaryColor: const Color(0xFF22C55E),
      baseMode: AppThemeModeOption.amoled,
      createdAt: DateTime(2026, 12, 26),
    );
    await controller.saveCustomTheme(forest, activate: true);

    expect(controller.isUsingCustomTheme, isTrue);
    expect(controller.activeCustomTheme?.name, 'Forest Night');
    expect(controller.effectiveModeOption, AppThemeModeOption.amoled);
    expect(controller.effectiveAccentColor.toARGB32(), const Color(0xFF22C55E).toARGB32());
    expect(controller.darkTheme.scaffoldBackgroundColor, BrandPalette.amoledBlack);

    // Reload into a brand-new controller to verify SQLite persistence.
    final reloaded = ThemeController(settingsRepository: db.settings);
    await reloaded.load();
    expect(reloaded.customThemes.length, 1);
    expect(reloaded.activeCustomTheme?.name, 'Forest Night');
    expect(reloaded.isUsingCustomTheme, isTrue);

    // Selecting a built-in accent switches away from the custom theme without deleting it.
    await reloaded.setAccentColor(const Color(0xFF6366F1));
    expect(reloaded.isUsingCustomTheme, isFalse);
    expect(reloaded.customThemes.length, 1);
    expect(reloaded.effectiveAccentColor.toARGB32(), const Color(0xFF6366F1).toARGB32());

    // Re-apply and then delete the custom theme -> cleanly falls back to built-in accent.
    await reloaded.applyCustomTheme('custom_forest');
    expect(reloaded.isUsingCustomTheme, isTrue);
    await reloaded.deleteCustomTheme('custom_forest');
    expect(reloaded.isUsingCustomTheme, isFalse);
    expect(reloaded.customThemes, isEmpty);
  });

  testWidgets('SettingsScreen creates a custom theme visually and differentiates it from App Accent Colors', (
    WidgetTester tester,
  ) async {
    final controller = ThemeController();
    await tester.pumpWidget(MobileBookReaderApp(themeController: controller));

    // Switch to Settings tab.
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('App Accent Colors'), findsOneWidget);

    // Scroll down to My Custom Themes section and open the Visual Color Creator.
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();

    expect(find.text('My Custom Themes'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('create_custom_theme_button')));
    await tester.pumpAndSettle();

    expect(find.text('Create Custom Theme'), findsOneWidget);
    expect(find.byKey(const ValueKey('visual_color_canvas')), findsOneWidget);
    expect(find.byKey(const ValueKey('visual_hue_bar')), findsOneWidget);

    // Pick a visual point on the 2D color canvas, pick AMOLED surface, name it, and save.
    await tester.tap(find.byKey(const ValueKey('visual_color_canvas')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('creator_surface_amoled')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('custom_theme_name_field')),
      'Aurora Dusk',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('save_custom_theme_button')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_custom_theme_button')));
    await tester.pumpAndSettle();

    // Custom theme is now active and displayed in My Custom Themes.
    expect(controller.isUsingCustomTheme, isTrue);
    expect(controller.activeCustomTheme?.name, 'Aurora Dusk');
    expect(controller.activeCustomTheme?.baseMode, AppThemeModeOption.amoled);
    expect(find.text('Aurora Dusk'), findsWidgets);
  });

  testWidgets('LunarLeafLogo switches between Light and Dark emblem variants with theme mode', (
    WidgetTester tester,
  ) async {
    final controller = ThemeController(initialMode: AppThemeModeOption.light);
    await tester.pumpWidget(MobileBookReaderApp(themeController: controller));
    await tester.pumpAndSettle();

    final crossFadesLight = tester.widgetList<AnimatedCrossFade>(
      find.byType(AnimatedCrossFade),
    );
    expect(crossFadesLight, isNotEmpty);
    expect(
      crossFadesLight.every((w) => w.crossFadeState == CrossFadeState.showSecond),
      isTrue,
    );

    await controller.setMode(AppThemeModeOption.dark);
    await tester.pumpAndSettle();

    final crossFadesDark = tester.widgetList<AnimatedCrossFade>(
      find.byType(AnimatedCrossFade),
    );
    expect(
      crossFadesDark.every((w) => w.crossFadeState == CrossFadeState.showFirst),
      isTrue,
    );
  });

  testWidgets('SettingsScreen exposes Touch Zones map, Swipe Gestures summary, and Page-Turn Effects', (
    WidgetTester tester,
  ) async {
    final db = await AppDatabase.openInMemory(
      factory: databaseFactoryFfiNoIsolate,
    );
    addTearDown(db.close);

    final controller = ThemeController(settingsRepository: db.settings);
    await tester.pumpWidget(
      MobileBookReaderApp(themeController: controller, database: db),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    // Scroll down to Page-Opening Effect card and select 3D Curl.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings_anim_curl')),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('settings_anim_curl')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings_page_effect_card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings_anim_curl')));
    await tester.pumpAndSettle();

    final savedMap = await db.settings.getJsonMap(ReaderSettings.storageKey);
    expect(savedMap, isNotNull);
    expect(
      ReaderSettings.fromJson(savedMap!).pageTurnAnimation,
      PageTurnAnimation.curl,
    );

    // Scroll down to Touch Zones & Swipe Gestures card and open the full editor.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings_open_controls_editor_button')),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('settings_open_controls_editor_button')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings_touch_zones_card')), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('settings_open_controls_editor_button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Controls, Gestures & Ergonomics'), findsOneWidget);
    expect(find.byKey(const ValueKey('tap_zone_cell_4')), findsOneWidget);
  });
}
