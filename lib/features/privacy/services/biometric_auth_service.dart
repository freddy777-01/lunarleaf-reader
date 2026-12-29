import 'package:flutter/services.dart';

/// Native Fingerprint / Face ID authentication bridge over
/// `com.lunarleaf/biometrics` (Android BiometricPrompt + iOS LocalAuthentication).
class BiometricAuthService {
  const BiometricAuthService({
    MethodChannel? channel,
    this.availabilityOverride,
    this.authenticateOverride,
  }) : _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'com.lunarleaf/biometrics';

  final MethodChannel _channel;
  final Future<bool> Function()? availabilityOverride;
  final Future<bool> Function(String reason)? authenticateOverride;

  Future<bool> isAvailable() async {
    final override = availabilityOverride;
    if (override != null) {
      return override();
    }
    try {
      final supported =
          await _channel.invokeMethod<bool>('canCheckBiometrics');
      return supported == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> authenticate({
    String reason = 'Authenticate to unlock LunarLeaf Reader',
  }) async {
    final override = authenticateOverride;
    if (override != null) {
      return override(reason);
    }
    try {
      final ok = await _channel.invokeMethod<bool>(
        'authenticate',
        {'reason': reason},
      );
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
