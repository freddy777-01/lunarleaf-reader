import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile_book_reader/app/app.dart';
import 'package:mobile_book_reader/core/constants/app_brand.dart';

void main() {
  testWidgets('LunarLeaf Reader renders home shell navigation and About sheet', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MobileBookReaderApp());

    expect(find.text('LunarLeaf Reader'), findsOneWidget);
    expect(find.text('Shelf'), findsWidgets);
    expect(find.text('My Files'), findsOneWidget);
    expect(find.text('Net Library'), findsOneWidget);
    expect(find.text('Stats'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    // About icon sits immediately to the left of the theme mode toggle icon.
    final aboutRect =
        tester.getRect(find.byKey(const ValueKey('about_app_button')));
    final themeRect =
        tester.getRect(find.byKey(const ValueKey('home_theme_mode_button')));
    expect(aboutRect.right, lessThanOrEqualTo(themeRect.left + 1));

    // Tapping About opens the About LunarLeaf Reader sheet.
    await tester.tap(find.byKey(const ValueKey('about_app_button')));
    await tester.pumpAndSettle();
    expect(find.text('Supported Formats'), findsOneWidget);
    expect(find.text('v${AppBrand.version}'), findsOneWidget);
    expect(find.byKey(const ValueKey('about_check_updates_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('about_licenses_button')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('about_licenses_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('about_licenses_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app_license_dialog')), findsOneWidget);
    expect(find.text('App License'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app_license_ok_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app_license_dialog')), findsNothing);

    await tester.ensureVisible(find.byKey(const ValueKey('about_close_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('about_close_button')));
    await tester.pumpAndSettle();
    expect(find.text('Supported Formats'), findsNothing);
  });
}
