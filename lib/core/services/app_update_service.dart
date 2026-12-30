import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_brand.dart';
import '../database/database.dart';

/// Build distribution channel for LunarLeaf Reader.
///
/// - [github]: Direct GitHub Releases APK with in-app APK download, SHA-256
///   integrity verification, and 1-tap native Android Package Installer.
/// - [store]: Store-safe build (Uptodown / Play Store / Galaxy Store) with
///   zero `REQUEST_INSTALL_PACKAGES` permission; opens the release/store page
///   in the browser instead of downloading APKs inside the app.
enum AppDistribution {
  github,
  store;

  String get label => switch (this) {
        AppDistribution.github => 'GitHub Direct',
        AppDistribution.store => 'App Store',
      };

  bool get supportsInAppApkInstall => this == AppDistribution.github;
}

/// Platform device metadata reported by the native Android updater bridge.
class UpdaterDeviceInfo {
  const UpdaterDeviceInfo({
    required this.supportedAbis,
    required this.versionName,
    required this.versionCode,
    required this.hasInstallPermissionDeclared,
    required this.canRequestPackageInstalls,
  });

  final List<String> supportedAbis;
  final String versionName;
  final int versionCode;
  final bool hasInstallPermissionDeclared;
  final bool canRequestPackageInstalls;

  factory UpdaterDeviceInfo.fallback() => const UpdaterDeviceInfo(
        supportedAbis: <String>['arm64-v8a'],
        versionName: AppBrand.version,
        versionCode: 1,
        hasInstallPermissionDeclared: false,
        canRequestPackageInstalls: false,
      );
}

/// Native installer status returned by [AppUpdaterPlatformBridge.installApk].
enum ApkInstallResult {
  launched,
  needsPermission,
  unsupportedFlavor,
  invalidFile,
  failed,
}

/// Injectable platform bridge so tests can mock native Android calls.
abstract class AppUpdaterPlatformBridge {
  Future<UpdaterDeviceInfo> getDeviceInfo();
  Future<bool> openUnknownSourcesSettings();
  Future<ApkInstallResult> installApk(String filePath);
  Future<bool> launchExternalUrl(Uri uri);
}

class MethodChannelAppUpdaterBridge implements AppUpdaterPlatformBridge {
  const MethodChannelAppUpdaterBridge();

  static const MethodChannel _channel = MethodChannel('com.lunarleaf/app_updater');

  @override
  Future<UpdaterDeviceInfo> getDeviceInfo() async {
    if (kIsWeb || !Platform.isAndroid) {
      return UpdaterDeviceInfo.fallback();
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getDeviceInfo');
      if (raw == null) return UpdaterDeviceInfo.fallback();
      final abis = (raw['supportedAbis'] as List<dynamic>? ?? const <dynamic>[])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
      return UpdaterDeviceInfo(
        supportedAbis: abis.isEmpty ? const <String>['arm64-v8a'] : abis,
        versionName: (raw['versionName'] as String?)?.trim().isNotEmpty == true
            ? (raw['versionName'] as String).trim()
            : AppBrand.version,
        versionCode: (raw['versionCode'] as num?)?.toInt() ?? 1,
        hasInstallPermissionDeclared:
            raw['hasInstallPermissionDeclared'] == true,
        canRequestPackageInstalls: raw['canRequestPackageInstalls'] == true,
      );
    } catch (_) {
      return UpdaterDeviceInfo.fallback();
    }
  }

  @override
  Future<bool> openUnknownSourcesSettings() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openUnknownSourcesSettings');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<ApkInstallResult> installApk(String filePath) async {
    if (kIsWeb || !Platform.isAndroid) {
      return ApkInstallResult.unsupportedFlavor;
    }
    try {
      final code = await _channel.invokeMethod<String>(
        'installApk',
        <String, dynamic>{'filePath': filePath},
      );
      return switch (code) {
        'launched' => ApkInstallResult.launched,
        'needs_permission' => ApkInstallResult.needsPermission,
        'unsupported_flavor' => ApkInstallResult.unsupportedFlavor,
        'invalid_file' => ApkInstallResult.invalidFile,
        _ => ApkInstallResult.failed,
      };
    } catch (_) {
      return ApkInstallResult.failed;
    }
  }

  @override
  Future<bool> launchExternalUrl(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}

/// A single downloadable file attached to a GitHub Release.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    return ReleaseAsset(
      name: (json['name'] as String? ?? '').trim(),
      downloadUrl: (json['browser_download_url'] as String? ?? '').trim(),
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Metadata for a published GitHub Release.
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.name,
    required this.releaseNotes,
    required this.htmlUrl,
    required this.publishedAt,
    required this.assets,
    this.selectedApkAsset,
    this.checksumAsset,
  });

  final String tagName;
  final String version;
  final String name;
  final String releaseNotes;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;
  final ReleaseAsset? selectedApkAsset;
  final ReleaseAsset? checksumAsset;

  String get formattedSize {
    final bytes = selectedApkAsset?.sizeBytes ?? 0;
    if (bytes <= 0) return '';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

/// Result of checking GitHub Releases for a newer version.
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    required this.distribution,
    required this.updateAvailable,
    required this.canInstallInApp,
    this.release,
    this.errorMessage,
  });

  final String currentVersion;
  final AppDistribution distribution;
  final bool updateAvailable;
  final bool canInstallInApp;
  final AppReleaseInfo? release;
  final String? errorMessage;

  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;
}

/// Download progress callback for in-app APK updates.
typedef UpdateDownloadProgressCallback = void Function(
  int receivedBytes,
  int totalBytes,
  String statusMessage,
);

/// Dual-flavor (GitHub Direct + Store) update checker and in-app APK updater.
class AppUpdateService {
  AppUpdateService({
    http.Client? httpClient,
    AppUpdaterPlatformBridge? platformBridge,
    Future<Directory> Function()? cacheDirectoryProvider,
    DateTime Function()? clock,
    this.distributionOverride,
    String? latestReleaseApiUrl,
  })  : _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null,
        _platformBridge =
            platformBridge ?? const MethodChannelAppUpdaterBridge(),
        _cacheDirectoryProvider =
            cacheDirectoryProvider ?? getTemporaryDirectory,
        _clock = clock ?? DateTime.now,
        _latestReleaseApiUrl =
            latestReleaseApiUrl ?? AppBrand.githubLatestReleaseApiUrl;

  static const String _autoCheckSettingKey = 'app_update_auto_check_v1';
  static const String _lastCheckedSettingKey = 'app_update_last_checked_ms_v1';
  static const String _skippedVersionSettingKey =
      'app_update_skipped_version_v1';
  static const Duration autoCheckCooldown = Duration(hours: 24);
  static const String _defineDistribution =
      String.fromEnvironment('APP_DISTRIBUTION');

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final AppUpdaterPlatformBridge _platformBridge;
  final Future<Directory> Function() _cacheDirectoryProvider;
  final DateTime Function() _clock;
  final AppDistribution? distributionOverride;
  final String _latestReleaseApiUrl;

  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  /// Resolves the active build distribution (`github` vs `store`) synchronously
  /// from compile-time flavor/dart-define configuration.
  static AppDistribution resolveCompileTimeDistribution() {
    final define = _defineDistribution.trim().toLowerCase();
    if (define == 'store') return AppDistribution.store;
    if (define == 'github') return AppDistribution.github;

    final flavor = (appFlavor ?? '').trim().toLowerCase();
    if (flavor == 'store') return AppDistribution.store;
    if (flavor == 'github') return AppDistribution.github;

    return AppDistribution.github;
  }

  /// Resolves the effective distribution taking both compile-time flavor and
  /// runtime Android manifest permission into account.
  Future<AppDistribution> resolveDistribution({
    UpdaterDeviceInfo? deviceInfo,
  }) async {
    if (distributionOverride != null) return distributionOverride!;
    final compileTime = resolveCompileTimeDistribution();
    if (compileTime == AppDistribution.store) return AppDistribution.store;

    if (!kIsWeb && Platform.isAndroid) {
      final info = deviceInfo ?? await _platformBridge.getDeviceInfo();
      if (!info.hasInstallPermissionDeclared) {
        return AppDistribution.store;
      }
    }
    return compileTime;
  }

  static Future<bool> getAutoCheckEnabled(
    AppDatabase? db, {
    AppDistribution? distribution,
  }) async {
    final defaultValue =
        (distribution ?? resolveCompileTimeDistribution()) ==
            AppDistribution.github;
    if (db == null) return defaultValue;
    final raw = await db.settings.getString(_autoCheckSettingKey);
    if (raw == null) return defaultValue;
    return raw == 'true';
  }

  static Future<void> setAutoCheckEnabled(AppDatabase? db, bool enabled) async {
    if (db == null) return;
    await db.settings.setString(_autoCheckSettingKey, enabled ? 'true' : 'false');
  }

  static Future<String?> getSkippedVersion(AppDatabase? db) async {
    if (db == null) return null;
    final value = await db.settings.getString(_skippedVersionSettingKey);
    if (value == null || value.trim().isEmpty) return null;
    return value.trim();
  }

  static Future<void> setSkippedVersion(AppDatabase? db, String? version) async {
    if (db == null) return;
    await db.settings.setString(
      _skippedVersionSettingKey,
      version == null ? '' : normalizeVersion(version),
    );
  }

  /// Checks whether enough time has elapsed since the last automatic check.
  Future<bool> shouldRunAutomaticCheck(AppDatabase? db) async {
    if (db == null) return false;
    final dist = await resolveDistribution();
    final enabled = await getAutoCheckEnabled(db, distribution: dist);
    if (!enabled) return false;

    final rawLast = await db.settings.getString(_lastCheckedSettingKey);
    final lastMs = int.tryParse(rawLast ?? '');
    if (lastMs == null || lastMs <= 0) return true;
    final elapsed = _clock().millisecondsSinceEpoch - lastMs;
    return elapsed >= autoCheckCooldown.inMilliseconds;
  }

  /// Performs an automatic background check (respecting 24h cooldown and
  /// user-skipped version) and returns a result only if a non-skipped update
  /// is available.
  Future<UpdateCheckResult?> checkForUpdateAutomatically(
    AppDatabase? db,
  ) async {
    if (!await shouldRunAutomaticCheck(db)) return null;
    final result = await checkForUpdate(db: db);
    if (result.hasError || !result.updateAvailable || result.release == null) {
      return null;
    }
    final skipped = await getSkippedVersion(db);
    if (skipped != null &&
        compareSemanticVersions(result.release!.version, skipped) <= 0) {
      return null;
    }
    return result;
  }

  /// Queries GitHub Releases `/releases/latest` and compares against the
  /// currently installed version.
  Future<UpdateCheckResult> checkForUpdate({AppDatabase? db}) async {
    final deviceInfo = await _platformBridge.getDeviceInfo();
    final distribution = await resolveDistribution(deviceInfo: deviceInfo);
    final currentVersion = normalizeVersion(
      deviceInfo.versionName.isNotEmpty ? deviceInfo.versionName : AppBrand.version,
    );

    if (db != null) {
      await db.settings.setString(
        _lastCheckedSettingKey,
        _clock().millisecondsSinceEpoch.toString(),
      );
    }

    try {
      final response = await _httpClient
          .get(
            Uri.parse(_latestReleaseApiUrl),
            headers: const <String, String>{
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'LunarLeaf-Reader-Updater',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 404) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          distribution: distribution,
          updateAvailable: false,
          canInstallInApp: false,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          distribution: distribution,
          updateAvailable: false,
          canInstallInApp: false,
          errorMessage:
              'GitHub Releases returned HTTP ${response.statusCode}. Please try again later.',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          distribution: distribution,
          updateAvailable: false,
          canInstallInApp: false,
          errorMessage: 'Unexpected release metadata format.',
        );
      }

      final tagName = (decoded['tag_name'] as String? ?? '').trim();
      if (tagName.isEmpty) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          distribution: distribution,
          updateAvailable: false,
          canInstallInApp: false,
        );
      }

      final latestVersion = normalizeVersion(tagName);
      final assetsRaw = decoded['assets'] as List<dynamic>? ?? const <dynamic>[];
      final assets = assetsRaw
          .whereType<Map<String, dynamic>>()
          .map(ReleaseAsset.fromJson)
          .where((a) => a.name.isNotEmpty && a.downloadUrl.isNotEmpty)
          .toList(growable: false);

      final selectedApk = selectBestApkAsset(
        assets: assets,
        supportedAbis: deviceInfo.supportedAbis,
        distribution: distribution,
      );
      final checksumAsset = assets.cast<ReleaseAsset?>().firstWhere(
            (a) => a != null && a.name.toUpperCase() == 'SHA256SUMS.TXT',
            orElse: () => null,
          );

      final release = AppReleaseInfo(
        tagName: tagName,
        version: latestVersion,
        name: (decoded['name'] as String?)?.trim().isNotEmpty == true
            ? (decoded['name'] as String).trim()
            : 'LunarLeaf Reader $tagName',
        releaseNotes: (decoded['body'] as String? ?? '').trim(),
        htmlUrl: (decoded['html_url'] as String?)?.trim().isNotEmpty == true
            ? (decoded['html_url'] as String).trim()
            : AppBrand.githubReleasesUrl,
        publishedAt: DateTime.tryParse(decoded['published_at'] as String? ?? ''),
        assets: assets,
        selectedApkAsset: selectedApk,
        checksumAsset: checksumAsset,
      );

      final isNewer = compareSemanticVersions(latestVersion, currentVersion) > 0;
      final canInstallInApp = distribution.supportsInAppApkInstall &&
          selectedApk != null &&
          (deviceInfo.hasInstallPermissionDeclared ||
              distributionOverride == AppDistribution.github);

      return UpdateCheckResult(
        currentVersion: currentVersion,
        distribution: distribution,
        updateAvailable: isNewer,
        canInstallInApp: canInstallInApp,
        release: release,
      );
    } catch (e) {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        distribution: distribution,
        updateAvailable: false,
        canInstallInApp: false,
        errorMessage: 'Could not check for updates: $e',
      );
    }
  }

  /// Downloads the release APK into `<cacheDir>/apk_updates/`, verifies its
  /// SHA-256 against `SHA256SUMS.txt` when available, and returns the local
  /// file path ready for [installDownloadedApk].
  Future<File> downloadAndVerifyApk({
    required AppReleaseInfo release,
    UpdateDownloadProgressCallback? onProgress,
  }) async {
    final apkAsset = release.selectedApkAsset;
    if (apkAsset == null) {
      throw StateError('No compatible APK asset found in ${release.tagName}.');
    }

    onProgress?.call(0, apkAsset.sizeBytes, 'Preparing download…');
    final cacheRoot = await _cacheDirectoryProvider();
    final updatesDir = Directory(p.join(cacheRoot.path, 'apk_updates'));
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    } else {
      // Remove stale previously downloaded APKs to keep device cache clean.
      await for (final entity in updatesDir.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.apk')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    }

    final safeFileName = p.basename(apkAsset.name);
    final destFile = File(p.join(updatesDir.path, safeFileName));
    final partFile = File('${destFile.path}.part');

    final request = http.Request('GET', Uri.parse(apkAsset.downloadUrl))
      ..headers['User-Agent'] = 'LunarLeaf-Reader-Updater';
    final streamed = await _httpClient
        .send(request)
        .timeout(const Duration(seconds: 30));

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw HttpException(
        'APK download failed (HTTP ${streamed.statusCode}).',
        uri: Uri.parse(apkAsset.downloadUrl),
      );
    }

    final totalBytes = streamed.contentLength ?? apkAsset.sizeBytes;
    var receivedBytes = 0;
    final sink = partFile.openWrite();
    final digestCapture = _SingleDigestSink();
    final shaSink = sha256.startChunkedConversion(digestCapture);

    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        shaSink.add(chunk);
        receivedBytes += chunk.length;
        onProgress?.call(receivedBytes, totalBytes, 'Downloading ${apkAsset.name}…');
      }
      await sink.flush();
      await sink.close();
      shaSink.close();
    } catch (e) {
      await sink.close();
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    }

    final actualSha256 = digestCapture.digest.toString().toLowerCase();

    // Verify integrity against SHA256SUMS.txt if published with the release.
    if (release.checksumAsset != null) {
      onProgress?.call(
        receivedBytes,
        totalBytes > 0 ? totalBytes : receivedBytes,
        'Verifying SHA-256 checksum…',
      );
      final expectedSha256 = await _fetchExpectedSha256(
        checksumUrl: release.checksumAsset!.downloadUrl,
        assetName: apkAsset.name,
      );
      if (expectedSha256 != null && expectedSha256 != actualSha256) {
        if (await partFile.exists()) {
          await partFile.delete();
        }
        throw const FormatException(
          'Downloaded APK failed SHA-256 integrity verification and was discarded.',
        );
      }
    }

    if (await destFile.exists()) {
      await destFile.delete();
    }
    return partFile.rename(destFile.path);
  }

  Future<String?> _fetchExpectedSha256({
    required String checksumUrl,
    required String assetName,
  }) async {
    try {
      final resp = await _httpClient
          .get(
            Uri.parse(checksumUrl),
            headers: const <String, String>{
              'User-Agent': 'LunarLeaf-Reader-Updater',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      return parseSha256ForAsset(resp.body, assetName);
    } catch (_) {
      return null;
    }
  }

  Future<ApkInstallResult> installDownloadedApk(String filePath) {
    return _platformBridge.installApk(filePath);
  }

  Future<bool> openUnknownSourcesSettings() {
    return _platformBridge.openUnknownSourcesSettings();
  }

  Future<bool> openReleasePage(AppReleaseInfo release) {
    final uri = Uri.tryParse(release.htmlUrl) ??
        Uri.parse(AppBrand.githubReleasesUrl);
    return _platformBridge.launchExternalUrl(uri);
  }

  /// Strips a leading `v`/`V` and optional `+build` suffix for clean display.
  static String normalizeVersion(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
      trimmed = trimmed.substring(1);
    }
    final plusIndex = trimmed.indexOf('+');
    if (plusIndex >= 0) {
      trimmed = trimmed.substring(0, plusIndex);
    }
    return trimmed.trim();
  }

  /// Compares two semantic version strings (`a` vs `b`).
  /// Returns `> 0` if `a > b`, `0` if equal, `< 0` if `a < b`.
  static int compareSemanticVersions(String a, String b) {
    final cleanA = normalizeVersion(a);
    final cleanB = normalizeVersion(b);
    final dashA = cleanA.indexOf('-');
    final dashB = cleanB.indexOf('-');
    final coreA = dashA >= 0 ? cleanA.substring(0, dashA) : cleanA;
    final coreB = dashB >= 0 ? cleanB.substring(0, dashB) : cleanB;
    final preA = dashA >= 0 ? cleanA.substring(dashA + 1) : '';
    final preB = dashB >= 0 ? cleanB.substring(dashB + 1) : '';

    final partsA = coreA.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final partsB = coreB.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final maxLen = partsA.length > partsB.length ? partsA.length : partsB.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < partsA.length ? partsA[i] : 0;
      final vb = i < partsB.length ? partsB[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }

    // Stable release (no pre-release suffix) is newer than a pre-release of the
    // same core version (e.g., 1.1.0 > 1.1.0-beta.1).
    if (preA.isEmpty && preB.isNotEmpty) return 1;
    if (preA.isNotEmpty && preB.isEmpty) return -1;
    return preA.compareTo(preB);
  }

  /// Picks the best APK asset for the device's ABI and active [distribution].
  static ReleaseAsset? selectBestApkAsset({
    required List<ReleaseAsset> assets,
    required List<String> supportedAbis,
    required AppDistribution distribution,
  }) {
    final allApks = assets
        .where((a) => a.name.toLowerCase().endsWith('.apk'))
        .toList(growable: false);
    if (allApks.isEmpty) return null;

    // Keep GitHub-flavor APKs separate from store-flavor APKs when both exist.
    final preferredPool = distribution == AppDistribution.store
        ? allApks
            .where((a) => a.name.toLowerCase().contains('-store-'))
            .toList(growable: false)
        : allApks
            .where((a) => !a.name.toLowerCase().contains('-store-'))
            .toList(growable: false);
    final pool = preferredPool.isNotEmpty ? preferredPool : allApks;

    for (final abi in supportedAbis) {
      final needle = abi.toLowerCase();
      for (final asset in pool) {
        if (asset.name.toLowerCase().contains(needle)) {
          return asset;
        }
      }
    }

    for (final asset in pool) {
      if (asset.name.toLowerCase().contains('universal')) {
        return asset;
      }
    }

    return pool.first;
  }

  /// Parses `sha256sum` output (`<64-hex>  <filename>`) for [assetName].
  static String? parseSha256ForAsset(String sumsContent, String assetName) {
    final target = p.basename(assetName).toLowerCase();
    for (final rawLine in LineSplitter.split(sumsContent)) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
      if (match == null) continue;
      final hash = match.group(1)!.toLowerCase();
      final name = p.basename(match.group(2)!.trim()).toLowerCase();
      if (name == target) return hash;
    }
    return null;
  }
}

class _SingleDigestSink implements Sink<Digest> {
  Digest? _value;

  Digest get digest => _value!;

  @override
  void add(Digest data) {
    _value = data;
  }

  @override
  void close() {}
}
