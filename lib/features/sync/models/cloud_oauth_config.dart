/// Central OAuth 2.0 application configuration for LunarLeaf Reader.
///
/// App publishers inject these values at build time using a git-ignored
/// `env/oauth.local.json` file (copy from `env/oauth.example.json`):
///
/// ```
/// flutter run --dart-define-from-file=env/oauth.local.json
/// flutter build apk --release --dart-define-from-file=env/oauth.local.json
/// ```
///
/// Once configured at build time, normal users connect Google Drive or
/// Dropbox with a single tap ("Sign in with Google" / "Connect Dropbox") and
/// tokens refresh automatically in the background.
abstract final class CloudOAuthConfig {
  /// Optional Web / Server OAuth Client ID from Google Cloud Console.
  /// On Android, registering your package name
  /// (`com.lunarleaf.reader`) and SHA-1 fingerprint as an
  /// Android OAuth Client in Google Cloud Console enables native Google Sign-In.
  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  /// Optional iOS OAuth Client ID from Google Cloud Console.
  static const String googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );

  /// Dropbox App Key (public PKCE client ID — no client secret required!).
  /// Create a free app at https://www.dropbox.com/developers/apps with
  /// redirect URI: `lunarleaf://oauth/dropbox`.
  static const String dropboxAppKey = String.fromEnvironment(
    'DROPBOX_APP_KEY',
    defaultValue: '',
  );

  /// Native deep-link redirect URI registered in AndroidManifest.xml and Info.plist.
  static const String dropboxRedirectUri = 'lunarleaf://oauth/dropbox';

  /// Least-privilege Google Drive scope: access LunarLeaf's synced files and
  /// user-opened files cleanly without requesting broad account permissions.
  static const List<String> googleDriveScopes = <String>[
    'https://www.googleapis.com/auth/drive.file',
  ];

  static bool get hasDropboxAppKey => dropboxAppKey.trim().isNotEmpty;
}
