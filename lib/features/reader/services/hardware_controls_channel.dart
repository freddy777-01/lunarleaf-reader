import 'package:flutter/services.dart';

/// Bridges native Android/iOS hardware volume-key interception, shake-to-speak
/// accelerometer detection, headset media buttons, and screen keep-awake flags.
class HardwareControlsChannel {
  static const MethodChannel _channel =
      MethodChannel('com.lunarleaf/hardware_controls');

  static void setVolumeKeyHandler(void Function(String key)? onKey) {
    if (onKey == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onHardwareKey' && call.arguments is String) {
        onKey(call.arguments as String);
      }
    });
  }

  static Future<void> setVolumeKeyIntercept(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setVolumeKeyIntercept', enabled);
    } on MissingPluginException {
      // Safe no-op in tests or platforms without native handler.
    } on PlatformException {
      // Ignore transient platform errors.
    }
  }

  static Future<void> setShakeToSpeakEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setShakeToSpeakEnabled', enabled);
    } on MissingPluginException {
      // Safe no-op in tests or platforms without native handler.
    } on PlatformException {
      // Ignore transient platform errors.
    }
  }

  static Future<void> setKeepScreenOn(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', enabled);
    } on MissingPluginException {
      // Safe no-op in tests or platforms without native handler.
    } on PlatformException {
      // Ignore transient platform errors.
    }
  }
}
