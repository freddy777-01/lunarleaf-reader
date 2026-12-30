import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_book_reader/core/database/database.dart';
import 'package:mobile_book_reader/core/services/app_update_service.dart';
import 'package:mobile_book_reader/features/settings/presentation/widgets/app_update_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePlatformBridge implements AppUpdaterPlatformBridge {
  _FakePlatformBridge({
    this.deviceInfo = const UpdaterDeviceInfo(
      supportedAbis: <String>['arm64-v8a', 'armeabi-v7a'],
      versionName: '1.0.0',
      versionCode: 1,
      hasInstallPermissionDeclared: true,
      canRequestPackageInstalls: true,
    ),
    this.installResult = ApkInstallResult.launched,
  });

  final UpdaterDeviceInfo deviceInfo;
  ApkInstallResult installResult;
  final List<String> installedPaths = <String>[];
  final List<Uri> launchedUrls = <Uri>[];
  int openedUnknownSourcesCount = 0;

  @override
  Future<UpdaterDeviceInfo> getDeviceInfo() async => deviceInfo;

  @override
  Future<ApkInstallResult> installApk(String filePath) async {
    installedPaths.add(filePath);
    return installResult;
  }

  @override
  Future<bool> launchExternalUrl(Uri uri) async {
    launchedUrls.add(uri);
    return true;
  }

  @override
  Future<bool> openUnknownSourcesSettings() async {
    openedUnknownSourcesCount++;
    return true;
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('AppUpdateService pure helpers', () {
    test('compares semantic versions accurately', () {
      expect(AppUpdateService.compareSemanticVersions('v1.0.1', '1.0.0'), greaterThan(0));
      expect(AppUpdateService.compareSemanticVersions('v1.10.0', '1.2.0'), greaterThan(0));
      expect(AppUpdateService.compareSemanticVersions('1.1.0', '1.1.0-beta.1'), greaterThan(0));
      expect(AppUpdateService.compareSemanticVersions('v1.0.0+5', '1.0.0'), equals(0));
      expect(AppUpdateService.compareSemanticVersions('1.0.0', 'v1.2.0'), lessThan(0));
    });

    test('selects matching ABI and separates github vs store APKs', () {
      const assets = <ReleaseAsset>[
        ReleaseAsset(
          name: 'LunarLeaf-Reader-v1.1.0-universal.apk',
          downloadUrl: 'https://example.com/universal.apk',
          sizeBytes: 80000000,
        ),
        ReleaseAsset(
          name: 'LunarLeaf-Reader-v1.1.0-arm64-v8a.apk',
          downloadUrl: 'https://example.com/arm64.apk',
          sizeBytes: 42000000,
        ),
        ReleaseAsset(
          name: 'LunarLeaf-Reader-v1.1.0-store-universal.apk',
          downloadUrl: 'https://example.com/store-universal.apk',
          sizeBytes: 80000000,
        ),
        ReleaseAsset(
          name: 'LunarLeaf-Reader-v1.1.0-store-arm64-v8a.apk',
          downloadUrl: 'https://example.com/store-arm64.apk',
          sizeBytes: 42000000,
        ),
      ];

      final githubArm64 = AppUpdateService.selectBestApkAsset(
        assets: assets,
        supportedAbis: const <String>['arm64-v8a', 'armeabi-v7a'],
        distribution: AppDistribution.github,
      );
      expect(githubArm64?.name, 'LunarLeaf-Reader-v1.1.0-arm64-v8a.apk');

      final githubFallback = AppUpdateService.selectBestApkAsset(
        assets: assets,
        supportedAbis: const <String>['riscv64'],
        distribution: AppDistribution.github,
      );
      expect(githubFallback?.name, 'LunarLeaf-Reader-v1.1.0-universal.apk');

      final storeArm64 = AppUpdateService.selectBestApkAsset(
        assets: assets,
        supportedAbis: const <String>['arm64-v8a'],
        distribution: AppDistribution.store,
      );
      expect(storeArm64?.name, 'LunarLeaf-Reader-v1.1.0-store-arm64-v8a.apk');
    });

    test('parses SHA256SUMS.txt entries reliably', () {
      final hash = 'a' * 64;
      final hash2 = 'b' * 64;
      final content = '''
$hash  LunarLeaf-Reader-v1.1.0-arm64-v8a.apk
$hash2 *LunarLeaf-Reader-v1.1.0-store-universal.apk
''';
      expect(
        AppUpdateService.parseSha256ForAsset(
          content,
          'LunarLeaf-Reader-v1.1.0-arm64-v8a.apk',
        ),
        hash,
      );
      expect(
        AppUpdateService.parseSha256ForAsset(
          content,
          'LunarLeaf-Reader-v1.1.0-store-universal.apk',
        ),
        hash2,
      );
      expect(AppUpdateService.parseSha256ForAsset(content, 'missing.apk'), isNull);
    });
  });

  group('AppUpdateService check, SHA-256 download & cooldown', () {
    late Directory tempDir;
    late AppDatabase db;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lunarleaf_updater_test_');
      db = await AppDatabase.open(
        databasePath: p.join(tempDir.path, 'updater.db'),
      );
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('downloads APK, verifies SHA-256, cleans stale cache, and rejects bad hash', () async {
      final apkBytes = utf8.encode('fake-apk-binary-payload-for-v1.1.0');
      final validHash = sha256.convert(apkBytes).toString();
      var returnTamperedHash = false;

      final mockClient = MockClient((request) async {
        final url = request.url.toString();
        if (url.endsWith('/releases/latest')) {
          return http.Response(
            jsonEncode({
              'tag_name': 'v1.1.0',
              'name': 'LunarLeaf Reader v1.1.0',
              'body': '- Dual-flavor auto-updater\n- Performance improvements',
              'html_url': 'https://github.com/freddy777-01/lunarleaf-reader/releases/tag/v1.1.0',
              'published_at': '2026-12-30T10:00:00Z',
              'assets': [
                {
                  'name': 'LunarLeaf-Reader-v1.1.0-arm64-v8a.apk',
                  'browser_download_url': 'https://downloads.test/arm64.apk',
                  'size': apkBytes.length,
                },
                {
                  'name': 'SHA256SUMS.txt',
                  'browser_download_url': 'https://downloads.test/SHA256SUMS.txt',
                  'size': 120,
                },
              ],
            }),
            200,
          );
        }
        if (url.endsWith('/arm64.apk')) {
          return http.Response.bytes(apkBytes, 200);
        }
        if (url.endsWith('/SHA256SUMS.txt')) {
          final hashToServe = returnTamperedHash ? ('0' * 64) : validHash;
          return http.Response(
            '$hashToServe  LunarLeaf-Reader-v1.1.0-arm64-v8a.apk\n',
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final bridge = _FakePlatformBridge();
      final service = AppUpdateService(
        httpClient: mockClient,
        platformBridge: bridge,
        cacheDirectoryProvider: () async => tempDir,
        distributionOverride: AppDistribution.github,
      );

      // Seed a stale APK that should be cleaned up on download.
      final updatesDir = Directory(p.join(tempDir.path, 'apk_updates'));
      await updatesDir.create(recursive: true);
      final staleApk = File(p.join(updatesDir.path, 'old-v1.0.0.apk'));
      await staleApk.writeAsString('stale');

      final check = await service.checkForUpdate(db: db);
      expect(check.updateAvailable, isTrue);
      expect(check.canInstallInApp, isTrue);
      expect(check.release?.version, '1.1.0');
      expect(check.release?.selectedApkAsset?.name, 'LunarLeaf-Reader-v1.1.0-arm64-v8a.apk');

      final downloaded = await service.downloadAndVerifyApk(release: check.release!);
      expect(await downloaded.exists(), isTrue);
      expect(await staleApk.exists(), isFalse);

      // Tampered checksum must throw and discard the file.
      returnTamperedHash = true;
      await expectLater(
        service.downloadAndVerifyApk(release: check.release!),
        throwsA(isA<FormatException>()),
      );
      expect(
        await File('${downloaded.path}.part').exists(),
        isFalse,
      );
    });

    test('respects 24h auto-check cooldown and skipped version', () async {
      var now = DateTime.utc(2026, 12, 30, 12, 0);
      var apiCalls = 0;

      final mockClient = MockClient((request) async {
        apiCalls++;
        return http.Response(
          jsonEncode({
            'tag_name': 'v1.1.0',
            'name': 'LunarLeaf Reader v1.1.0',
            'body': 'Bug fixes',
            'html_url': 'https://github.com/freddy777-01/lunarleaf-reader/releases/tag/v1.1.0',
            'assets': [
              {
                'name': 'LunarLeaf-Reader-v1.1.0-arm64-v8a.apk',
                'browser_download_url': 'https://downloads.test/arm64.apk',
                'size': 1024,
              },
            ],
          }),
          200,
        );
      });

      final service = AppUpdateService(
        httpClient: mockClient,
        platformBridge: _FakePlatformBridge(),
        cacheDirectoryProvider: () async => tempDir,
        clock: () => now,
        distributionOverride: AppDistribution.github,
      );

      // First automatic check runs and finds v1.1.0.
      final first = await service.checkForUpdateAutomatically(db);
      expect(first?.updateAvailable, isTrue);
      expect(apiCalls, 1);

      // Within 24h cooldown, automatic check does NOT hit the network.
      now = now.add(const Duration(hours: 6));
      final withinCooldown = await service.checkForUpdateAutomatically(db);
      expect(withinCooldown, isNull);
      expect(apiCalls, 1);

      // Skip v1.1.0 and advance past 24h -> still suppressed.
      await AppUpdateService.setSkippedVersion(db, '1.1.0');
      now = now.add(const Duration(hours: 25));
      final afterSkip = await service.checkForUpdateAutomatically(db);
      expect(afterSkip, isNull);
      expect(apiCalls, 2);
    });
  });

  group('AppUpdateDialog UI (github vs store flavors)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lunarleaf_dialog_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('github flavor downloads, handles unknown-apps permission, and installs', (tester) async {
      final apkBytes = utf8.encode('verified-apk-content');
      final validHash = sha256.convert(apkBytes).toString();
      final mockClient = MockClient((request) async {
        if (request.url.toString().endsWith('.apk')) {
          return http.Response.bytes(apkBytes, 200);
        }
        return http.Response('$validHash  LunarLeaf-Reader-v1.1.0-arm64-v8a.apk\n', 200);
      });
      final bridge = _FakePlatformBridge(
        installResult: ApkInstallResult.needsPermission,
      );
      final service = AppUpdateService(
        httpClient: mockClient,
        platformBridge: bridge,
        cacheDirectoryProvider: () async => tempDir,
        distributionOverride: AppDistribution.github,
      );
      const release = AppReleaseInfo(
        tagName: 'v1.1.0',
        version: '1.1.0',
        name: 'LunarLeaf Reader v1.1.0',
        releaseNotes: 'Added dual-flavor in-app updates.',
        htmlUrl: 'https://github.com/freddy777-01/lunarleaf-reader/releases/tag/v1.1.0',
        publishedAt: null,
        assets: <ReleaseAsset>[],
        selectedApkAsset: ReleaseAsset(
          name: 'LunarLeaf-Reader-v1.1.0-arm64-v8a.apk',
          downloadUrl: 'https://downloads.test/arm64.apk',
          sizeBytes: 2048,
        ),
        checksumAsset: ReleaseAsset(
          name: 'SHA256SUMS.txt',
          downloadUrl: 'https://downloads.test/SHA256SUMS.txt',
          sizeBytes: 120,
        ),
      );
      const result = UpdateCheckResult(
        currentVersion: '1.0.0',
        distribution: AppDistribution.github,
        updateAvailable: true,
        canInstallInApp: true,
        release: release,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdateDialog(result: result, service: service),
          ),
        ),
      );

      expect(find.text('SHA-256 Verified'), findsOneWidget);
      expect(find.text('Download & Install'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('app_update_install_button')));
      for (var i = 0; i < 40 && bridge.installedPaths.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Permission banner appears and Unknown Apps settings button works.
      expect(find.byKey(const ValueKey('app_update_error_banner')), findsNothing);
      expect(bridge.installedPaths, hasLength(1));
      expect(find.byKey(const ValueKey('app_update_permission_banner')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('app_update_open_settings_button')));
      await tester.pumpAndSettle();
      expect(bridge.openedUnknownSourcesCount, 1);

      // Once user grants permission, tapping "Install Now" launches installer using cached APK.
      bridge.installResult = ApkInstallResult.launched;
      expect(find.text('Install Now'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('app_update_install_button')));
      for (var i = 0; i < 40 && bridge.installedPaths.length < 2; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(bridge.installedPaths.length, 2);
    });

    testWidgets('store flavor opens release page in browser and hides in-app installer', (tester) async {
      final bridge = _FakePlatformBridge(
        deviceInfo: const UpdaterDeviceInfo(
          supportedAbis: <String>['arm64-v8a'],
          versionName: '1.0.0',
          versionCode: 1,
          hasInstallPermissionDeclared: false,
          canRequestPackageInstalls: false,
        ),
      );
      final service = AppUpdateService(
        httpClient: MockClient((_) async => http.Response('', 200)),
        platformBridge: bridge,
        cacheDirectoryProvider: () async => tempDir,
        distributionOverride: AppDistribution.store,
      );
      const release = AppReleaseInfo(
        tagName: 'v1.1.0',
        version: '1.1.0',
        name: 'LunarLeaf Reader v1.1.0',
        releaseNotes: 'Store release notes.',
        htmlUrl: 'https://github.com/freddy777-01/lunarleaf-reader/releases/tag/v1.1.0',
        publishedAt: null,
        assets: <ReleaseAsset>[],
      );
      const result = UpdateCheckResult(
        currentVersion: '1.0.0',
        distribution: AppDistribution.store,
        updateAvailable: true,
        canInstallInApp: false,
        release: release,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdateDialog(result: result, service: service),
          ),
        ),
      );

      expect(find.text('App Store'), findsOneWidget);
      expect(find.byKey(const ValueKey('app_update_install_button')), findsNothing);
      expect(find.byKey(const ValueKey('app_update_open_release_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('app_update_open_release_button')));
      await tester.pumpAndSettle();
      expect(
        bridge.launchedUrls.single.toString(),
        'https://github.com/freddy777-01/lunarleaf-reader/releases/tag/v1.1.0',
      );
    });
  });
}
