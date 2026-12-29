import 'package:flutter/material.dart';

import '../core/constants/app_brand.dart';
import '../core/database/database.dart';
import '../core/theme/theme.dart';
import '../features/home/presentation/home_shell_screen.dart';
import '../features/onboarding/services/onboarding_service.dart';
import '../features/privacy/presentation/app_lock_screen.dart';
import '../features/privacy/services/privacy_lock_controller.dart';

class MobileBookReaderApp extends StatefulWidget {
  const MobileBookReaderApp({
    super.key,
    this.database,
    this.themeController,
    this.privacyLockController,
    this.enableFirstLaunchOnboarding = false,
  });

  final AppDatabase? database;
  final ThemeController? themeController;
  final PrivacyLockController? privacyLockController;
  final bool enableFirstLaunchOnboarding;

  @override
  State<MobileBookReaderApp> createState() => _MobileBookReaderAppState();
}

class _MobileBookReaderAppState extends State<MobileBookReaderApp> {
  late final ThemeController _controller;
  late final bool _ownsController;
  late final PrivacyLockController _privacyController;
  late final bool _ownsPrivacyController;

  @override
  void initState() {
    super.initState();
    if (widget.themeController != null) {
      _controller = widget.themeController!;
      _ownsController = false;
    } else {
      _controller = ThemeController(
        settingsRepository: widget.database?.settings,
      );
      _ownsController = true;
      _controller.load();
    }

    if (widget.privacyLockController != null) {
      _privacyController = widget.privacyLockController!;
      _ownsPrivacyController = false;
    } else {
      _privacyController = PrivacyLockController(
        settingsRepository: widget.database?.settings,
      );
      _ownsPrivacyController = true;
      _privacyController.load();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    if (_ownsPrivacyController) {
      _privacyController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppDatabaseScope(
      database: widget.database,
      child: OnboardingScope(
        autoTriggerFirstLaunch: widget.enableFirstLaunchOnboarding,
        child: ThemeControllerScope(
          controller: _controller,
          child: PrivacyLockScope(
            controller: _privacyController,
            child: ListenableBuilder(
              listenable: _controller,
              builder: (context, _) {
                return MaterialApp(
                  title: AppBrand.fullName,
                  debugShowCheckedModeBanner: false,
                  theme: _controller.lightTheme,
                  darkTheme: _controller.darkTheme,
                  themeMode: _controller.flutterThemeMode,
                  home: AppLockGate(
                    controller: _privacyController,
                    child: const HomeShellScreen(),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
