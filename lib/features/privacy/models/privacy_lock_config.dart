import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

enum AppLockKind {
  pin('pin', 'PIN (4–6 digits)'),
  password('password', 'Password');

  const AppLockKind(this.id, this.label);
  final String id;
  final String label;

  static AppLockKind fromId(String? id) => AppLockKind.values.firstWhere(
        (k) => k.id == id,
        orElse: () => AppLockKind.pin,
      );
}

/// Persisted configuration for App Lock (PIN/Password + Biometric) and the
/// hidden password-protected Private Shelf Vault.
///
/// Passcodes are never stored in plaintext—only salted SHA-256 digests.
class PrivacyLockConfig {
  const PrivacyLockConfig({
    this.appLockEnabled = false,
    this.lockKind = AppLockKind.pin,
    this.passcodeSalt = '',
    this.passcodeHash = '',
    this.biometricEnabled = false,
    this.relockTimeoutSeconds = 0,
    this.privateShelfEnabled = false,
    this.privateShelfKind = AppLockKind.pin,
    this.privateShelfSalt = '',
    this.privateShelfHash = '',
  });

  static const String storageKey = 'privacy_lock_config_v1';

  final bool appLockEnabled;
  final AppLockKind lockKind;
  final String passcodeSalt;
  final String passcodeHash;
  final bool biometricEnabled;

  /// Seconds in background before automatically re-locking (`0` = immediately).
  final int relockTimeoutSeconds;

  final bool privateShelfEnabled;
  final AppLockKind privateShelfKind;
  final String privateShelfSalt;
  final String privateShelfHash;

  bool get hasAppPasscode =>
      passcodeSalt.isNotEmpty && passcodeHash.isNotEmpty;

  bool get hasPrivateShelfPasscode =>
      privateShelfSalt.isNotEmpty && privateShelfHash.isNotEmpty;

  bool get isAppLockConfigured => appLockEnabled && hasAppPasscode;

  bool get isPrivateShelfProtected =>
      privateShelfEnabled && (hasPrivateShelfPasscode || hasAppPasscode);

  static String generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  static String hashPasscode(String passcode, String salt) {
    final bytes = utf8.encode('$salt::$passcode');
    return sha256.convert(bytes).toString();
  }

  bool verifyAppPasscode(String candidate) {
    if (!hasAppPasscode) return false;
    return hashPasscode(candidate, passcodeSalt) == passcodeHash;
  }

  bool verifyPrivateShelfPasscode(String candidate) {
    if (hasPrivateShelfPasscode) {
      return hashPasscode(candidate, privateShelfSalt) == privateShelfHash;
    }
    return verifyAppPasscode(candidate);
  }

  PrivacyLockConfig copyWith({
    bool? appLockEnabled,
    AppLockKind? lockKind,
    String? passcodeSalt,
    String? passcodeHash,
    bool? biometricEnabled,
    int? relockTimeoutSeconds,
    bool? privateShelfEnabled,
    AppLockKind? privateShelfKind,
    String? privateShelfSalt,
    String? privateShelfHash,
  }) {
    return PrivacyLockConfig(
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      lockKind: lockKind ?? this.lockKind,
      passcodeSalt: passcodeSalt ?? this.passcodeSalt,
      passcodeHash: passcodeHash ?? this.passcodeHash,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      relockTimeoutSeconds: relockTimeoutSeconds ?? this.relockTimeoutSeconds,
      privateShelfEnabled: privateShelfEnabled ?? this.privateShelfEnabled,
      privateShelfKind: privateShelfKind ?? this.privateShelfKind,
      privateShelfSalt: privateShelfSalt ?? this.privateShelfSalt,
      privateShelfHash: privateShelfHash ?? this.privateShelfHash,
    );
  }

  Map<String, Object?> toJson() => {
        'appLockEnabled': appLockEnabled,
        'lockKind': lockKind.id,
        'passcodeSalt': passcodeSalt,
        'passcodeHash': passcodeHash,
        'biometricEnabled': biometricEnabled,
        'relockTimeoutSeconds': relockTimeoutSeconds,
        'privateShelfEnabled': privateShelfEnabled,
        'privateShelfKind': privateShelfKind.id,
        'privateShelfSalt': privateShelfSalt,
        'privateShelfHash': privateShelfHash,
      };

  factory PrivacyLockConfig.fromJson(Map<String, Object?> json) {
    return PrivacyLockConfig(
      appLockEnabled: (json['appLockEnabled'] as bool?) ?? false,
      lockKind: AppLockKind.fromId(json['lockKind'] as String?),
      passcodeSalt: (json['passcodeSalt'] as String?) ?? '',
      passcodeHash: (json['passcodeHash'] as String?) ?? '',
      biometricEnabled: (json['biometricEnabled'] as bool?) ?? false,
      relockTimeoutSeconds: (json['relockTimeoutSeconds'] as int?) ?? 0,
      privateShelfEnabled: (json['privateShelfEnabled'] as bool?) ?? false,
      privateShelfKind: AppLockKind.fromId(json['privateShelfKind'] as String?),
      privateShelfSalt: (json['privateShelfSalt'] as String?) ?? '',
      privateShelfHash: (json['privateShelfHash'] as String?) ?? '',
    );
  }
}
