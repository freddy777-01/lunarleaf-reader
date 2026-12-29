import 'dart:async';

import 'package:flutter/services.dart';

/// Represents an inbound OS Open-With file or Home Screen Widget deep-link
/// routed into LunarLeaf Reader from Android/iOS.
sealed class ExternalLaunchRequest {
  const ExternalLaunchRequest();
}

class OpenBookFileRequest extends ExternalLaunchRequest {
  const OpenBookFileRequest(this.filePath);
  final String filePath;
}

class OpenBookByIdRequest extends ExternalLaunchRequest {
  const OpenBookByIdRequest(this.bookId);
  final String bookId;
}

class OpenStatsTabRequest extends ExternalLaunchRequest {
  const OpenStatsTabRequest();
}

/// Bridges Android `ACTION_VIEW` / iOS `application(_:open:options:)` file
/// launches and Home Screen Widget deep links (`lunarleaf://open-book?id=...`,
/// `lunarleaf://stats`) into Flutter.
class ExternalFileOpenService {
  ExternalFileOpenService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.lunarleaf/external_file';

  final MethodChannel _channel;
  final StreamController<ExternalLaunchRequest> _controller =
      StreamController<ExternalLaunchRequest>.broadcast();
  bool _initialized = false;

  Stream<ExternalLaunchRequest> get requests => _controller.stream;

  static ExternalLaunchRequest? parsePayload(Object? raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return null;
      return parseDeepLinkOrPath(trimmed);
    }
    if (raw is Map) {
      final type = raw['type']?.toString();
      if (type == 'file') {
        final path = raw['path']?.toString().trim() ?? '';
        return path.isEmpty ? null : OpenBookFileRequest(path);
      }
      if (type == 'book_id') {
        final id = raw['bookId']?.toString().trim() ?? '';
        return id.isEmpty ? null : OpenBookByIdRequest(id);
      }
      if (type == 'stats') {
        return const OpenStatsTabRequest();
      }
    }
    return null;
  }

  static ExternalLaunchRequest? parseDeepLinkOrPath(String value) {
    if (value.startsWith('lunarleaf://')) {
      final uri = Uri.tryParse(value);
      if (uri == null) return null;
      if (uri.host == 'open-book') {
        final id = uri.queryParameters['id']?.trim() ?? '';
        return id.isEmpty ? null : OpenBookByIdRequest(id);
      }
      if (uri.host == 'stats') {
        return const OpenStatsTabRequest();
      }
      return null;
    }
    return OpenBookFileRequest(value);
  }

  /// Registers the live MethodChannel listener and consumes any cold-start
  /// pending file/deep-link request.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onExternalLaunch' ||
          call.method == 'onExternalFileOpened') {
        final parsed = parsePayload(call.arguments);
        if (parsed != null && !_controller.isClosed) {
          _controller.add(parsed);
        }
      }
    });

    try {
      final pending =
          await _channel.invokeMethod<Object?>('consumePendingExternalLaunch');
      final parsed = parsePayload(pending);
      if (parsed != null && !_controller.isClosed) {
        _controller.add(parsed);
      }
    } on MissingPluginException {
      // Expected in widget tests or desktop platforms without native handler.
    } on PlatformException {
      // Ignore transient platform errors at cold start.
    }
  }

  /// Emits a launch request programmatically (useful for tests).
  void emitForTesting(ExternalLaunchRequest request) {
    if (!_controller.isClosed) {
      _controller.add(request);
    }
  }

  void dispose() {
    if (_initialized) {
      _channel.setMethodCallHandler(null);
    }
    _controller.close();
  }
}
