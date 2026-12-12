import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'platform_channel.dart';

/// Android 安装器桥（`AppInstallerPlugin.kt`）：读设备 ABI、检查/申请「安装未知应用」
/// 权限、把已校验的 APK 交给系统安装器。其他平台一律视为不支持。
class AppInstaller {
  const AppInstaller();

  static const _channel = AppMethodChannel('fqapp/app_installer');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<List<String>> supportedAbis() async {
    if (!supported) return const [];
    try {
      final abis = await _channel.invokeMethod<List<dynamic>>('supportedAbis');
      return abis?.whereType<String>().toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> canInstall() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 打开本应用的「安装未知应用」授权页。
  Future<void> openInstallSettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openInstallSettings');
    } catch (_) {}
  }

  /// 拉起系统安装器；原生侧找不到可处理的 Activity 时返回 false。
  Future<bool> install(File apk) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('install', {
            'path': apk.path,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 下载目录：缓存目录下的 `app_update/`，与 `update_file_paths.xml` 对应。
  Future<Directory> downloadDirectory() async {
    final cache = await getTemporaryDirectory();
    return Directory('${cache.path}/app_update');
  }
}
