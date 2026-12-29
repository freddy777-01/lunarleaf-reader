import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../models/cloud_oauth_config.dart';
import '../models/sync_models.dart';

/// Raised when a developer-level OAuth client configuration is missing or the
/// user cancels sign-in.
class CloudOAuthException implements Exception {
  const CloudOAuthException(this.message, {this.isUserCanceled = false});

  final String message;
  final bool isUserCanceled;

  @override
  String toString() => message;
}

/// Successful OAuth 2.0 sign-in or token refresh payload.
class CloudOAuthTokenResult {
  const CloudOAuthTokenResult({
    required this.accessToken,
    this.refreshToken = '',
    this.expiresAt,
    this.accountName = '',
    this.accountEmail = '',
  });

  final String accessToken;
  final String refreshToken;
  final DateTime? expiresAt;
  final String accountName;
  final String accountEmail;
}

/// PKCE S256 verifier + challenge pair.
class PkcePair {
  const PkcePair({
    required this.codeVerifier,
    required this.codeChallenge,
  });

  final String codeVerifier;
  final String codeChallenge;
}

/// Handles normal-user one-tap OAuth sign-in & automatic background token
/// refresh for **Google Drive** (native `google_sign_in` v7) and **Dropbox**
/// (OAuth 2.0 PKCE + `lunarleaf://oauth/dropbox` deep-link redirect).
class CloudOAuthService {
  CloudOAuthService({http.Client? client}) : _client = client ?? http.Client();

  static const MethodChannel _redirectChannel = MethodChannel(
    'com.lunarleaf/oauth_redirect',
  );

  static bool _googleInitialized = false;

  final http.Client _client;
  Completer<Uri>? _pendingRedirectCompleter;

  // --- Google Drive (Native Sign in with Google) ---

  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    final serverId = CloudOAuthConfig.googleServerClientId.trim();
    final iosId = CloudOAuthConfig.googleIosClientId.trim();
    await GoogleSignIn.instance.initialize(
      clientId: !kIsWeb && Platform.isIOS && iosId.isNotEmpty ? iosId : null,
      serverClientId: serverId.isNotEmpty ? serverId : null,
    );
    _googleInitialized = true;
  }

  /// Launches the native Android/iOS "Sign in with Google" sheet and requests
  /// Google Drive authorization in one flow.
  Future<CloudOAuthTokenResult> signInWithGoogle() async {
    try {
      await _ensureGoogleInitialized();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const CloudOAuthException(
          'Google Sign-In is not supported on this platform.',
        );
      }

      final account = await GoogleSignIn.instance.authenticate(
        scopeHint: CloudOAuthConfig.googleDriveScopes,
      );

      final authz = await account.authorizationClient.authorizationForScopes(
            CloudOAuthConfig.googleDriveScopes,
          ) ??
          await account.authorizationClient.authorizeScopes(
            CloudOAuthConfig.googleDriveScopes,
          );

      return CloudOAuthTokenResult(
        accessToken: authz.accessToken,
        expiresAt: DateTime.now().add(const Duration(minutes: 55)),
        accountName: account.displayName ?? '',
        accountEmail: account.email,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const CloudOAuthException(
          'Google sign-in was canceled.',
          isUserCanceled: true,
        );
      }
      throw CloudOAuthException(
        'Google Sign-In failed (${e.code.name}). '
        'Make sure this app\'s Android package & SHA-1 are registered in Google Cloud Console.'
        '${e.description != null ? ' (${e.description})' : ''}',
      );
    } on MissingPluginException {
      throw const CloudOAuthException(
        'Google Sign-In requires a full app rebuild on Android or iOS.',
      );
    }
  }

  /// Silently refreshes the Google Drive access token in the background without
  /// prompting the user. Returns `null` if the user must sign in interactively.
  Future<CloudOAuthTokenResult?> refreshGoogleToken({
    String? previousAccessToken,
    bool forceRefresh = false,
  }) async {
    try {
      await _ensureGoogleInitialized();
      if (forceRefresh &&
          previousAccessToken != null &&
          previousAccessToken.isNotEmpty) {
        await GoogleSignIn.instance.authorizationClient
            .clearAuthorizationToken(accessToken: previousAccessToken);
      }

      final account =
          await GoogleSignIn.instance.attemptLightweightAuthentication();
      final authClient =
          account?.authorizationClient ?? GoogleSignIn.instance.authorizationClient;
      final authz = await authClient.authorizationForScopes(
        CloudOAuthConfig.googleDriveScopes,
      );
      if (authz == null) return null;

      return CloudOAuthTokenResult(
        accessToken: authz.accessToken,
        expiresAt: DateTime.now().add(const Duration(minutes: 55)),
        accountName: account?.displayName ?? '',
        accountEmail: account?.email ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  // --- Dropbox (OAuth 2.0 PKCE + Deep-Link Redirect) ---

  /// Generates a RFC 7636 PKCE S256 verifier and challenge pair.
  static PkcePair generatePkcePair([Random? random]) {
    final rng = random ?? Random.secure();
    final verifierBytes = List<int>.generate(48, (_) => rng.nextInt(256));
    final verifier = base64UrlEncode(verifierBytes).replaceAll('=', '');
    final digest = sha256.convert(ascii.encode(verifier));
    final challenge = base64UrlEncode(digest.bytes).replaceAll('=', '');
    return PkcePair(codeVerifier: verifier, codeChallenge: challenge);
  }

  /// Builds the Dropbox OAuth 2.0 PKCE authorization URL requesting offline
  /// refresh tokens so users stay signed in permanently.
  static Uri buildDropboxAuthUri({
    required String appKey,
    required String codeChallenge,
    required String state,
    String redirectUri = CloudOAuthConfig.dropboxRedirectUri,
  }) {
    return Uri.https('www.dropbox.com', '/oauth2/authorize', {
      'client_id': appKey.trim(),
      'response_type': 'code',
      'token_access_type': 'offline',
      'code_challenge': codeChallenge,
      'code_challenge_method': 'S256',
      'redirect_uri': redirectUri,
      'state': state,
    });
  }

  /// Launches the Dropbox browser sign-in flow using OAuth 2.0 PKCE and waits
  /// for the `lunarleaf://oauth/dropbox` deep-link callback.
  Future<CloudOAuthTokenResult> signInWithDropbox({
    String? appKeyOverride,
  }) async {
    final appKey = (appKeyOverride ?? CloudOAuthConfig.dropboxAppKey).trim();
    if (appKey.isEmpty) {
      throw const CloudOAuthException(
        'Dropbox App Key is not configured in this build yet. '
        'Add DROPBOX_APP_KEY in lib/features/sync/models/cloud_oauth_config.dart (or via --dart-define=DROPBOX_APP_KEY=...).',
      );
    }

    final pkce = generatePkcePair();
    final stateBytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final state = base64UrlEncode(stateBytes).replaceAll('=', '');

    final authUri = buildDropboxAuthUri(
      appKey: appKey,
      codeChallenge: pkce.codeChallenge,
      state: state,
    );

    _installRedirectHandler();
    // Clear any stale redirect URI before starting a fresh OAuth attempt.
    try {
      await _redirectChannel.invokeMethod<String>('consumePendingRedirectUrl');
    } catch (_) {}

    final completer = Completer<Uri>();
    _pendingRedirectCompleter = completer;

    final launched = await launchUrl(
      authUri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      _pendingRedirectCompleter = null;
      throw const CloudOAuthException(
        'Could not open the browser for Dropbox sign-in.',
      );
    }

    Uri callbackUri;
    try {
      callbackUri = await completer.future.timeout(
        const Duration(minutes: 3),
        onTimeout: () => throw const CloudOAuthException(
          'Dropbox sign-in timed out. Please try again.',
          isUserCanceled: true,
        ),
      );
    } finally {
      _pendingRedirectCompleter = null;
    }

    final err = callbackUri.queryParameters['error'];
    if (err != null && err.isNotEmpty) {
      throw CloudOAuthException(
        err == 'access_denied'
            ? 'Dropbox sign-in was canceled.'
            : 'Dropbox sign-in error: $err',
        isUserCanceled: err == 'access_denied',
      );
    }

    final returnedState = callbackUri.queryParameters['state'];
    if (returnedState != state) {
      throw const CloudOAuthException(
        'Security state mismatch during Dropbox sign-in. Please retry.',
      );
    }

    final code = callbackUri.queryParameters['code'];
    if (code == null || code.isEmpty) {
      throw const CloudOAuthException(
        'Dropbox did not return an authorization code.',
      );
    }

    return exchangeDropboxCode(
      appKey: appKey,
      code: code,
      codeVerifier: pkce.codeVerifier,
    );
  }

  /// Exchanges a Dropbox OAuth 2.0 PKCE authorization code for an access token
  /// and long-lived refresh token, then fetches the connected account profile.
  Future<CloudOAuthTokenResult> exchangeDropboxCode({
    required String appKey,
    required String code,
    required String codeVerifier,
    String redirectUri = CloudOAuthConfig.dropboxRedirectUri,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('https://api.dropboxapi.com/oauth2/token'),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: {
            'code': code,
            'grant_type': 'authorization_code',
            'client_id': appKey.trim(),
            'code_verifier': codeVerifier,
            'redirect_uri': redirectUri,
          },
        )
        .timeout(const Duration(seconds: 25));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw CloudOAuthException(
        'Dropbox token exchange failed (HTTP ${resp.statusCode}).',
      );
    }

    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final accessToken = (json['access_token'] as String?) ?? '';
    final refreshToken = (json['refresh_token'] as String?) ?? '';
    final expiresIn = (json['expires_in'] as num?)?.toInt();
    if (accessToken.isEmpty) {
      throw const CloudOAuthException('Dropbox returned an empty access token.');
    }

    final profile = await _fetchDropboxAccountProfile(accessToken);
    return CloudOAuthTokenResult(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresIn != null
          ? DateTime.now().add(Duration(seconds: expiresIn))
          : null,
      accountName: profile.name,
      accountEmail: profile.email,
    );
  }

  /// Automatically refreshes an expired Dropbox access token using the stored
  /// `refresh_token` with zero user interaction.
  Future<CloudOAuthTokenResult?> refreshDropboxToken({
    required String refreshToken,
    String? appKeyOverride,
    String existingName = '',
    String existingEmail = '',
  }) async {
    final appKey = (appKeyOverride ?? CloudOAuthConfig.dropboxAppKey).trim();
    if (refreshToken.trim().isEmpty || appKey.isEmpty) return null;

    final resp = await _client
        .post(
          Uri.parse('https://api.dropboxapi.com/oauth2/token'),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': refreshToken.trim(),
            'client_id': appKey,
          },
        )
        .timeout(const Duration(seconds: 25));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return null;
    }

    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final accessToken = (json['access_token'] as String?) ?? '';
    final expiresIn = (json['expires_in'] as num?)?.toInt();
    if (accessToken.isEmpty) return null;

    return CloudOAuthTokenResult(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: expiresIn != null
          ? DateTime.now().add(Duration(seconds: expiresIn))
          : null,
      accountName: existingName,
      accountEmail: existingEmail,
    );
  }

  Future<({String name, String email})> _fetchDropboxAccountProfile(
    String accessToken,
  ) async {
    try {
      final resp = await _client
          .post(
            Uri.parse('https://api.dropboxapi.com/2/users/get_current_account'),
            headers: {'Authorization': 'Bearer $accessToken'},
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final nameMap = data['name'] as Map?;
        final displayName = (nameMap?['display_name'] as String?) ?? '';
        final email = (data['email'] as String?) ?? '';
        return (name: displayName, email: email);
      }
    } catch (_) {}
    return (name: '', email: '');
  }

  /// Signs out of the connected OAuth provider cleanly.
  Future<void> signOut(
    CloudProviderType provider, {
    String? currentAccessToken,
  }) async {
    if (provider == CloudProviderType.googleDrive) {
      try {
        await _ensureGoogleInitialized();
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    } else if (provider == CloudProviderType.dropbox &&
        currentAccessToken != null &&
        currentAccessToken.isNotEmpty) {
      try {
        await _client.post(
          Uri.parse('https://api.dropboxapi.com/2/auth/token/revoke'),
          headers: {'Authorization': 'Bearer $currentAccessToken'},
        ).timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
  }

  void _installRedirectHandler() {
    _redirectChannel.setMethodCallHandler((call) async {
      if (call.method == 'onOAuthRedirect') {
        final raw = call.arguments as String?;
        if (raw != null && raw.isNotEmpty) {
          final parsed = Uri.tryParse(raw);
          if (parsed != null &&
              _pendingRedirectCompleter != null &&
              !_pendingRedirectCompleter!.isCompleted) {
            _pendingRedirectCompleter!.complete(parsed);
          }
        }
      }
    });
  }

  void dispose() => _client.close();
}
