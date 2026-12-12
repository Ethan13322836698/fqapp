import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'app_build_info.dart';

/// 检查更新失败（网络、限流、响应格式不对、校验不通过……）。
/// [message] 可直接给用户看。
class AppUpdateException implements Exception {
  const AppUpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class AppReleaseAsset {
  const AppReleaseAsset({
    required this.name,
    required this.url,
    required this.size,
    this.digest,
  });

  final String name;
  final String url;
  final int size;

  /// GitHub 在资产上给出的 `sha256:<hex>`，可能缺失。
  final String? digest;
}

class AppRelease {
  const AppRelease({
    required this.tag,
    required this.version,
    required this.notes,
    required this.pageUrl,
    required this.assets,
  });

  final String tag;
  final List<int> version;
  final String notes;
  final String pageUrl;
  final Map<String, AppReleaseAsset> assets;

  String get versionText => version.join('.');
}

/// 一次「有新版本」的检查结果。[apk] 为空表示这台设备没有匹配的安装包
/// （例如 x86 设备），界面只提供「前往发布页」。
class AppUpdateInfo {
  const AppUpdateInfo({required this.release, this.apk, this.checksums});

  final AppRelease release;
  final AppReleaseAsset? apk;
  final AppReleaseAsset? checksums;
}

/// 取消下载用的令牌；下载循环在每个分片之间检查它。
class AppUpdateCancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

class AppUpdateService {
  AppUpdateService({
    http.Client? client,
    this.currentVersion = AppBuildInfo.version,
    this.repository = defaultRepository,
  }) : _client = client ?? http.Client();

  static const defaultRepository = 'ch6vip/novel-sound';

  /// 发布页，检查失败或没有匹配安装包时的兜底入口。
  static const releasesPage = 'https://github.com/$defaultRepository/releases';

  final http.Client _client;
  final String currentVersion;
  final String repository;

  static const _timeout = Duration(seconds: 20);
  static const _checksumsName = 'SHA256SUMS';

  /// `1.0.207 (213)` / `v1.0.208` / `1.2.3-beta` → `[1, 0, 207]`；解析不出返回 null。
  static List<int>? parseVersion(String text) {
    final match = RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(text);
    if (match == null) return null;
    return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
  }

  /// 逐段比较，[a] 更新返回正数。
  static int compareVersions(List<int> a, List<int> b) {
    for (var i = 0; i < 3; i++) {
      final diff = a[i].compareTo(b[i]);
      if (diff != 0) return diff;
    }
    return 0;
  }

  /// 按设备支持的 ABI 优先级挑发布资产名；CI 只产出这两个 ABI 的安装包。
  static String? apkNameForAbis(List<String> abis) {
    for (final abi in abis) {
      if (abi == 'arm64-v8a' || abi == 'armeabi-v7a') {
        return 'app-$abi-release.apk';
      }
    }
    return null;
  }

  /// `sha256sum` 输出：`<hex>  <name>`，二进制模式时名字前带 `*`。
  static String? checksumFor(String sums, String name) {
    for (final line in const LineSplitter().convert(sums)) {
      final match = RegExp(
        r'^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$',
      ).firstMatch(line.trim());
      if (match != null && match.group(2) == name) {
        return match.group(1)!.toLowerCase();
      }
    }
    return null;
  }

  static AppRelease parseRelease(Map<String, dynamic> json) {
    final tag = json['tag_name'];
    final version = tag is String ? parseVersion(tag) : null;
    if (version == null) {
      throw const AppUpdateException('发布信息里没有可识别的版本号');
    }
    final assets = <String, AppReleaseAsset>{};
    final rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final raw in rawAssets) {
        if (raw is! Map) continue;
        final name = raw['name'];
        final url = raw['browser_download_url'];
        if (name is! String || url is! String) continue;
        final digest = raw['digest'];
        assets[name] = AppReleaseAsset(
          name: name,
          url: url,
          size: (raw['size'] as num?)?.toInt() ?? 0,
          digest: digest is String && digest.startsWith('sha256:')
              ? digest.substring(7).toLowerCase()
              : null,
        );
      }
    }
    return AppRelease(
      tag: tag as String,
      version: version,
      notes: (json['body'] as String?)?.trim() ?? '',
      pageUrl: (json['html_url'] as String?) ?? releasesPage,
      assets: assets,
    );
  }

  /// 有更高的正式版就返回 [AppUpdateInfo]，已是最新返回 null。
  /// [abis] 是设备的 `Build.SUPPORTED_ABIS`；非 Android 传空列表。
  Future<AppUpdateInfo?> check({List<String> abis = const []}) async {
    final current = parseVersion(currentVersion);
    if (current == null) {
      throw const AppUpdateException('无法识别当前版本号');
    }
    final http.Response response;
    try {
      response = await _client
          .get(
            Uri.https('api.github.com', '/repos/$repository/releases/latest'),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'X-GitHub-Api-Version': '2022-11-28',
            },
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const AppUpdateException('连接 GitHub 超时');
    } on Exception {
      throw const AppUpdateException('无法连接 GitHub，请检查网络');
    }
    if (response.statusCode == 403 || response.statusCode == 429) {
      throw const AppUpdateException('GitHub 请求过于频繁，请稍后再试');
    }
    if (response.statusCode != 200) {
      throw AppUpdateException('检查更新失败（HTTP ${response.statusCode}）');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const AppUpdateException('发布信息格式不正确');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const AppUpdateException('发布信息格式不正确');
    }
    final release = parseRelease(decoded);
    if (compareVersions(release.version, current) <= 0) return null;
    final apkName = apkNameForAbis(abis);
    return AppUpdateInfo(
      release: release,
      apk: apkName == null ? null : release.assets[apkName],
      checksums: release.assets[_checksumsName],
    );
  }

  /// 下载 [info.apk] 到 [directory]，校验 SHA-256 后返回最终文件路径。
  /// 校验值缺失或不一致一律失败并删除文件，绝不把未校验的包交给系统安装器。
  Future<File> download(
    AppUpdateInfo info,
    Directory directory, {
    void Function(int received, int total)? onProgress,
    AppUpdateCancelToken? cancel,
  }) async {
    final apk = info.apk;
    if (apk == null) {
      throw const AppUpdateException('没有适配本机的安装包');
    }
    final expected = await _expectedChecksum(info, apk);
    await directory.create(recursive: true);
    final target = File('${directory.path}/${info.release.tag}-${apk.name}');
    final part = File('${target.path}.part');
    if (await target.exists()) {
      if (await _sha256Of(target) == expected) return target;
      await target.delete();
    }
    IOSink? sink;
    try {
      final response = await _client
          .send(http.Request('GET', Uri.parse(apk.url)))
          .timeout(_timeout);
      if (response.statusCode != 200) {
        throw AppUpdateException('下载失败（HTTP ${response.statusCode}）');
      }
      final total = response.contentLength ?? apk.size;
      var received = 0;
      sink = part.openWrite();
      await for (final chunk in response.stream.timeout(_timeout)) {
        if (cancel?.isCancelled ?? false) {
          throw const AppUpdateException('已取消下载');
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (await _sha256Of(part) != expected) {
        throw const AppUpdateException('安装包校验失败，请重试或前往发布页下载');
      }
      await part.rename(target.path);
      return target;
    } on TimeoutException {
      throw const AppUpdateException('下载超时，请检查网络后重试');
    } on SocketException {
      throw const AppUpdateException('下载中断，请检查网络后重试');
    } on http.ClientException {
      throw const AppUpdateException('下载中断，请检查网络后重试');
    } finally {
      await sink?.close().catchError((Object _) {});
      if (await part.exists()) {
        await part.delete().catchError((Object _) => part);
      }
    }
  }

  Future<String> _expectedChecksum(
    AppUpdateInfo info,
    AppReleaseAsset apk,
  ) async {
    final sums = info.checksums;
    if (sums != null) {
      try {
        final response = await _client
            .get(Uri.parse(sums.url))
            .timeout(_timeout);
        if (response.statusCode == 200) {
          final hex = checksumFor(utf8.decode(response.bodyBytes), apk.name);
          if (hex != null) return hex;
        }
      } on Exception {
        // Fall through to the digest GitHub put on the asset itself.
      }
    }
    final digest = apk.digest;
    if (digest != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      return digest;
    }
    throw const AppUpdateException('拿不到安装包校验值，为安全起见已停止，请前往发布页下载');
  }

  static Future<String> _sha256Of(File file) async =>
      (await sha256.bind(file.openRead()).first).toString();

  /// 清理 [directory] 里不再需要的安装包与残留的 `.part`。
  static Future<void> cleanup(Directory directory, {String? keep}) async {
    if (!await directory.exists()) return;
    await for (final entity in directory.list()) {
      if (entity is File && entity.path != keep) {
        await entity.delete().catchError((Object _) => entity);
      }
    }
  }

  void close() => _client.close();
}
