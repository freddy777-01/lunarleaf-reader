import 'package:flutter/widgets.dart';

import 'app_database.dart';

/// InheritedWidget providing [AppDatabase] throughout the widget tree.
class AppDatabaseScope extends InheritedWidget {
  const AppDatabaseScope({
    super.key,
    required this.database,
    required super.child,
  });

  final AppDatabase? database;

  static AppDatabase? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AppDatabaseScope>()
        ?.database;
  }

  static AppDatabase of(BuildContext context) {
    final db = maybeOf(context);
    assert(db != null, 'No AppDatabase found in AppDatabaseScope.');
    return db!;
  }

  @override
  bool updateShouldNotify(AppDatabaseScope oldWidget) =>
      database != oldWidget.database;
}
