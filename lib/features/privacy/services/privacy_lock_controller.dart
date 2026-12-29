import 'package:flutter/widgets.dart';

import '../../../core/database/repositories/settings_repository.dart';
import '../models/privacy_lock_config.dart';
import 'biometric_auth_service.dart';

/// Manages App Lock state, background auto-relock timing, biometric unlock,
/// and Private Shelf Vault passcode verification.
class PrivacyLockController extends ChangeNotifier {
  PrivacyLockController({
    SettingsRepository? settingsRepository,
    BiometricAuthService? biometricService,
    DateTime Function()? clock,
  })  : _settings = settingsRepository,
        biometrics = biometricService ?? const BiometricAuthService(),
        _clock = clock ?? DateTime.now;

  final SettingsRepository? _settings;
  final BiometricAuthService biometrics;
  final DateTime Function() _clock;

  PrivacyLockConfig _config = const PrivacyLockConfig();
  bool _isLoaded = false;
  bool _isAppLocked = false;
  bool _biometricAvailable = false;
  DateTime? _backgroundedAt;

  PrivacyLockConfig get config => _config;
  bool get isLoaded => _isLoaded;
  bool get isAppLocked => _isAppLocked;
  bool get biometricAvailable => _biometricAvailable;

  Future<void> load() async {
    final map = await _settings?.getJsonMap(PrivacyLockConfig.storageKey);
    if (map != null) {
      _config = PrivacyLockConfig.fromJson(map);
    }
    _biometricAvailable = await biometrics.isAvailable();
    _isAppLocked = _config.isAppLockConfigured;
    _isLoaded = true;
    notifyListeners();
  }

  Future<void> _save(PrivacyLockConfig next) async {
    _config = next;
    notifyListeners();
    await _settings?.setJsonMap(PrivacyLockConfig.storageKey, next.toJson());
  }

  Future<void> enableAppLock({
    required String passcode,
    required AppLockKind kind,
    bool biometricEnabled = false,
  }) async {
    final trimmed = passcode.trim();
    if (trimmed.isEmpty) return;
    final salt = PrivacyLockConfig.generateSalt();
    final hash = PrivacyLockConfig.hashPasscode(trimmed, salt);
    await _save(
      _config.copyWith(
        appLockEnabled: true,
        lockKind: kind,
        passcodeSalt: salt,
        passcodeHash: hash,
        biometricEnabled: biometricEnabled && _biometricAvailable,
      ),
    );
    _isAppLocked = false;
    notifyListeners();
  }

  Future<void> disableAppLock() async {
    await _save(
      _config.copyWith(
        appLockEnabled: false,
        biometricEnabled: false,
      ),
    );
    _isAppLocked = false;
    notifyListeners();
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await _save(_config.copyWith(biometricEnabled: enabled));
  }

  Future<void> setRelockTimeoutSeconds(int seconds) async {
    await _save(_config.copyWith(relockTimeoutSeconds: seconds.clamp(0, 3600)));
  }

  Future<void> configurePrivateShelf({
    required bool enabled,
    String? passcode,
    AppLockKind kind = AppLockKind.pin,
  }) async {
    var next = _config.copyWith(
      privateShelfEnabled: enabled,
      privateShelfKind: kind,
    );
    if (passcode != null && passcode.trim().isNotEmpty) {
      final salt = PrivacyLockConfig.generateSalt();
      final hash = PrivacyLockConfig.hashPasscode(passcode.trim(), salt);
      next = next.copyWith(
        privateShelfSalt: salt,
        privateShelfHash: hash,
      );
    }
    await _save(next);
  }

  bool unlockAppWithPasscode(String candidate) {
    if (!_config.isAppLockConfigured) {
      _isAppLocked = false;
      notifyListeners();
      return true;
    }
    if (_config.verifyAppPasscode(candidate.trim())) {
      _isAppLocked = false;
      _backgroundedAt = null;
      notifyListeners();
      return true;
    }
    return false;
  }

  Future<bool> unlockAppWithBiometrics() async {
    if (!_config.isAppLockConfigured || !_config.biometricEnabled) {
      return false;
    }
    final ok = await biometrics.authenticate(
      reason: 'Unlock LunarLeaf Reader',
    );
    if (ok) {
      _isAppLocked = false;
      _backgroundedAt = null;
      notifyListeners();
    }
    return ok;
  }

  bool verifyPrivateShelfPasscode(String candidate) {
    if (!_config.isPrivateShelfProtected) return true;
    return _config.verifyPrivateShelfPasscode(candidate.trim());
  }

  Future<bool> unlockPrivateShelfWithBiometrics() async {
    if (!_config.biometricEnabled || !_biometricAvailable) return false;
    return biometrics.authenticate(
      reason: 'Unlock Private Shelf Vault',
    );
  }

  void lockNow() {
    if (!_config.isAppLockConfigured) return;
    _isAppLocked = true;
    notifyListeners();
  }

  void onAppBackgrounded() {
    if (!_config.isAppLockConfigured) return;
    _backgroundedAt = _clock();
  }

  void onAppResumed() {
    if (!_config.isAppLockConfigured) return;
    final pausedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (pausedAt == null) return;
    final elapsed = _clock().difference(pausedAt).inSeconds;
    if (elapsed >= _config.relockTimeoutSeconds) {
      _isAppLocked = true;
      notifyListeners();
    }
  }
}

class PrivacyLockScope extends InheritedNotifier<PrivacyLockController> {
  const PrivacyLockScope({
    super.key,
    required PrivacyLockController controller,
    required super.child,
  }) : super(notifier: controller);

  static PrivacyLockController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<PrivacyLockScope>()
        ?.notifier;
  }

  static PrivacyLockController of(BuildContext context) {
    final ctrl = maybeOf(context);
    assert(ctrl != null, 'No PrivacyLockScope found in context.');
    return ctrl!;
  }
}
