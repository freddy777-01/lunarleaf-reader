import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app.dart';
import 'core/database/database.dart';
import 'core/theme/theme.dart';
import 'features/onboarding/services/starter_sample_book_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final database = await AppDatabase.open();
  await StarterSampleBookService.seedIfFirstLaunch(database: database);
  final themeController = ThemeController(
    settingsRepository: database.settings,
  );
  await themeController.load();

  runApp(
    MobileBookReaderApp(
      database: database,
      themeController: themeController,
      enableFirstLaunchOnboarding: true,
    ),
  );
}
