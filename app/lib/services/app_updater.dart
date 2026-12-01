import 'dart:convert';
import 'dart:io';

const String kAppVersion = '0.2.1';
const int kAppBuildNumber = 3;
const String kGithubRepo = 'xiecheesejohn/BabelFloat';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.tagName,
    required this.version,
    required this.releaseNotes,
    required this.htmlUrl,
    this.assetName,
    this.assetUrl,
    this.assetSize = 0,
  });

  final String tagName;
  final String version;
  final String releaseNotes;
  final String htmlUrl;
  final String? assetName;
  final String? assetUrl;
  final int assetSize;

  String get formattedSize {
    if (assetSize <= 0) return '';
    return '${(assetSize / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Compare two semantic version strings (`v0.2.1`, `0.2.0+2`, `v0.2.1-dev.abc`).
/// Returns >0 if [a] > [b], 0 if equal, <0 if [a] < [b].
int compareSemver(String a, String b) {
  List<int> parseCore(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final plusIdx = s.indexOf('+');
    if (plusIdx >= 0) s = s.substring(0, plusIdx);
    final dashIdx = s.indexOf('-');
    if (dashIdx >= 0) s = s.substring(0, dashIdx);
    final parts = s.split('.');
    return List<int>.generate(3, (i) {
      if (i >= parts.length) return 0;
      return int.tryParse(parts[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    });
  }

  bool isPre(String raw) {
    var s = raw.trim();
    final plusIdx = s.indexOf('+');
    if (plusIdx >= 0) s = s.substring(0, plusIdx);
    return s.contains('-');
  }

  final pa = parseCore(a);
  final pb = parseCore(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  final preA = isPre(a);
  final preB = isPre(b);
  if (preA == preB) return 0;
  return preA ? -1 : 1;
}

({String platform, String arch}) detectPlatformArch({
  String? androidAbiOverride,
}) {
  if (Platform.isAndroid) {
    final abi = (androidAbiOverride ?? '').trim().toLowerCase();
    return (
      platform: 'android',
      arch: abi.isNotEmpty ? abi : 'arm64-v8a',
    );
  }
  if (Platform.isWindows) {
    final procArch =
        (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '').toLowerCase();
    final isArm = procArch.contains('arm64') || procArch.contains('aarch64');
    return (platform: 'windows', arch: isArm ? 'arm64' : 'x64');
  }
  if (Platform.isLinux) {
    final ver = Platform.version.toLowerCase();
    final isArm = ver.contains('arm64') || ver.contains('aarch64');
    return (platform: 'linux', arch: isArm ? 'arm64' : 'x64');
  }
  if (Platform.isMacOS) {
    final ver = Platform.version.toLowerCase();
    final isArm = ver.contains('arm64') || ver.contains('aarch64');
    return (platform: 'macos', arch: isArm ? 'arm64' : 'x64');
  }
  return (platform: Platform.operatingSystem, arch: 'unknown');
}

/// Match the best release asset for [platform] and [arch], supporting both
/// versioned (`BabelFloat-v0.2.1-android-arm64-v8a.apk`) and legacy filenames.
Map<String, dynamic>? pickReleaseAsset(
  List<Map<String, dynamic>> assets, {
  required String platform,
  required String arch,
}) {
  final p = platform.toLowerCase();
  final a = arch.toLowerCase();

  String expectedExt;
  if (p == 'android') {
    expectedExt = '.apk';
  } else if (p == 'windows') {
    expectedExt = '.zip';
  } else if (p == 'linux') {
    expectedExt = '.tar.gz';
  } else if (p == 'macos') {
    expectedExt = '.dmg';
  } else {
    expectedExt = '';
  }

  final archTokens = <String>[
    a,
    if (a.contains('arm64') || a.contains('aarch64')) ...['arm64-v8a', 'arm64', 'aarch64'],
    if (a.contains('x64') || a.contains('x86_64') || a.contains('amd64')) ...[
      'x64',
      'x86_64',
      'amd64',
    ],
  ];

  int scoreAsset(Map<String, dynamic> asset) {
    final name = (asset['name'] as String? ?? '').toLowerCase();
    final url = (asset['browser_download_url'] as String? ?? '').trim();
    if (name.isEmpty || url.isEmpty) return -1;
    if (expectedExt.isNotEmpty && !name.endsWith(expectedExt)) return -1;

    var score = 0;
    if (name.contains(p)) score += 10;
    for (final tok in archTokens) {
      if (tok.isNotEmpty && name.contains(tok)) {
        score += (tok == a) ? 10 : 6;
        break;
      }
    }
    return score;
  }

  Map<String, dynamic>? best;
  var bestScore = -1;
  for (final asset in assets) {
    final s = scoreAsset(asset);
    if (s > bestScore) {
      bestScore = s;
      best = asset;
    }
  }
  return bestScore >= 0 ? best : null;
}

Future<AppUpdateInfo?> fetchLatestRelease({
  Uri? apiUri,
  required String platform,
  required String arch,
  String currentVersion = kAppVersion,
}) async {
  final uri = apiUri ??
      Uri.parse('https://api.github.com/repos/$kGithubRepo/releases/latest');
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..userAgent = 'BabelFloat/$currentVersion';
  try {
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final resp = await req.close().timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw HttpException('HTTP ${resp.statusCode}', uri: uri);
    }
    final body = await resp.transform(utf8.decoder).join();
    final map = jsonDecode(body) as Map<String, dynamic>;
    final tagName = (map['tag_name'] as String? ?? '').trim();
    if (tagName.isEmpty) return null;
    final cleanVersion = tagName.startsWith('v') || tagName.startsWith('V')
        ? tagName.substring(1)
        : tagName;
    final htmlUrl = (map['html_url'] as String? ??
            'https://github.com/$kGithubRepo/releases/latest')
        .trim();
    final notes = (map['body'] as String? ?? '').trim();
    final rawAssets = (map['assets'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final matched =
        pickReleaseAsset(rawAssets, platform: platform, arch: arch);
    return AppUpdateInfo(
      tagName: tagName,
      version: cleanVersion,
      releaseNotes: notes,
      htmlUrl: htmlUrl,
      assetName: matched?['name'] as String?,
      assetUrl: matched?['browser_download_url'] as String?,
      assetSize: (matched?['size'] as num?)?.toInt() ?? 0,
    );
  } finally {
    client.close(force: true);
  }
}
