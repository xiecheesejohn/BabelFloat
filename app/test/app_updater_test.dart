import 'dart:convert';
import 'dart:io';

import 'package:babelfloat/services/app_updater.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compareSemver handles v-prefixes, build numbers, and prereleases', () {
    expect(compareSemver('v0.2.1', '0.2.0+2'), greaterThan(0));
    expect(compareSemver('0.10.0', '0.2.9'), greaterThan(0));
    expect(compareSemver('v0.2.0', '0.2.0+5'), equals(0));
    expect(compareSemver('0.2.0', 'v0.2.1'), lessThan(0));
    expect(compareSemver('v0.2.1', 'v0.2.1-dev.abc1234'), greaterThan(0));
    expect(compareSemver('v0.2.1-dev.abc1234', 'v0.2.0'), greaterThan(0));
  });

  test('pickReleaseAsset selects matching version+arch asset for all platforms',
      () {
    final versionedAssets = <Map<String, dynamic>>[
      {
        'name': 'BabelFloat-v0.2.1-macos-arm64.dmg',
        'browser_download_url': 'https://example.com/mac.dmg',
        'size': 52428800,
      },
      {
        'name': 'BabelFloat-v0.2.1-windows-x64.zip',
        'browser_download_url': 'https://example.com/win.zip',
        'size': 62914560,
      },
      {
        'name': 'BabelFloat-v0.2.1-linux-x64.tar.gz',
        'browser_download_url': 'https://example.com/linux.tar.gz',
        'size': 58000000,
      },
      {
        'name': 'BabelFloat-v0.2.1-android-arm64-v8a.apk',
        'browser_download_url': 'https://example.com/android.apk',
        'size': 48413788,
      },
    ];

    expect(
      pickReleaseAsset(versionedAssets, platform: 'android', arch: 'arm64-v8a')?[
          'name'],
      equals('BabelFloat-v0.2.1-android-arm64-v8a.apk'),
    );
    expect(
      pickReleaseAsset(versionedAssets, platform: 'windows', arch: 'x64')?['name'],
      equals('BabelFloat-v0.2.1-windows-x64.zip'),
    );
    expect(
      pickReleaseAsset(versionedAssets, platform: 'linux', arch: 'x64')?['name'],
      equals('BabelFloat-v0.2.1-linux-x64.tar.gz'),
    );
    expect(
      pickReleaseAsset(versionedAssets, platform: 'macos', arch: 'arm64')?['name'],
      equals('BabelFloat-v0.2.1-macos-arm64.dmg'),
    );

    // Backward-compatible matching for legacy v0.2.0 asset filenames
    final legacyAssets = <Map<String, dynamic>>[
      {
        'name': 'BabelFloat-android-arm64.apk',
        'browser_download_url': 'https://example.com/legacy.apk',
        'size': 30000000,
      },
    ];
    expect(
      pickReleaseAsset(legacyAssets, platform: 'android', arch: 'arm64-v8a')?[
          'name'],
      equals('BabelFloat-android-arm64.apk'),
    );
  });

  test('fetchLatestRelease parses GitHub Releases API response end-to-end',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    server.listen((req) {
      req.response.statusCode = 200;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'tag_name': 'v0.2.1',
        'html_url': 'https://github.com/xiecheesejohn/BabelFloat/releases/tag/v0.2.1',
        'body': '- 16KB page-size support\n- In-app updater',
        'assets': [
          {
            'name': 'BabelFloat-v0.2.1-android-arm64-v8a.apk',
            'browser_download_url': 'https://example.com/BabelFloat-v0.2.1-android-arm64-v8a.apk',
            'size': 48413788,
          },
        ],
      }));
      req.response.close();
    });

    final info = await fetchLatestRelease(
      apiUri: Uri.parse('http://127.0.0.1:${server.port}/releases/latest'),
      platform: 'android',
      arch: 'arm64-v8a',
      currentVersion: '0.2.0',
    );

    expect(info, isNotNull);
    expect(info!.tagName, equals('v0.2.1'));
    expect(info.version, equals('0.2.1'));
    expect(info.assetName, equals('BabelFloat-v0.2.1-android-arm64-v8a.apk'));
    expect(info.formattedSize, equals('46.2 MB'));
    expect(compareSemver(info.version, '0.2.0'), greaterThan(0));
  });
}
