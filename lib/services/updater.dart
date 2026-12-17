import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateInfo {
  final int build;
  final String version;
  final String apkUrl;
  final String pageUrl;
  final String notes;
  UpdateInfo(this.build, this.version, this.apkUrl, this.pageUrl, this.notes);
}

/// Checks GitHub Releases of Moksh-05/MokshPlayer for a newer build.
class Updater {
  static const repo = 'Moksh-05/MokshPlayer';
  static const releasesPage = 'https://github.com/$repo/releases/latest';

  static Future<int> currentBuild() async =>
      int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;

  static Future<String> currentVersion() async {
    final p = await PackageInfo.fromPlatform();
    return '${p.version} (build ${p.buildNumber})';
  }

  /// Returns null when already up to date. Throws a readable message on failure.
  static Future<UpdateInfo?> check() async {
    http.Response r;
    try {
      r = await http.get(Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw 'GitHub did not answer. Check your internet and try again.';
    } catch (_) {
      throw 'No internet connection.';
    }
    if (r.statusCode == 404) throw 'No releases found yet.';
    if (r.statusCode == 403) throw 'GitHub is limiting requests. Try again in an hour.';
    if (r.statusCode != 200) throw 'Update check failed (HTTP ${r.statusCode}).';
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final tag = (j['tag_name'] as String?) ?? '';
    final build = int.tryParse(RegExp(r'(\d+)$').firstMatch(tag)?.group(1) ?? '') ?? 0;
    final assets = ((j['assets'] as List?) ?? const []).cast<Map>();
    final apk = assets.where((a) => (a['name'] as String).endsWith('.apk')).firstOrNull;
    if (apk == null) throw 'The latest release has no APK yet. It may still be building.';
    if (build <= await currentBuild()) return null;
    return UpdateInfo(build, tag, apk['browser_download_url'] as String,
        (j['html_url'] as String?) ?? releasesPage, (j['body'] as String?) ?? '');
  }

  /// Downloads the APK and opens Android's installer. Progress is 0-100.
  static Stream<OtaEvent> install(UpdateInfo u) =>
      OtaUpdate().execute(u.apkUrl, destinationFilename: 'MokshPlayer-${u.build}.apk');

  static Future<void> openInBrowser([String url = releasesPage]) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}
