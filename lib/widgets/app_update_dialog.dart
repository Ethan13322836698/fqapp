import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_build_info.dart';
import '../services/app_installer.dart';
import '../services/app_update.dart';

/// 「检查更新」的完整流程：转圈检查 → 已是最新 / 失败提示 / 新版本弹窗。
/// Android 上弹窗可以直接下载、校验并调起系统安装器；其他平台只给发布页入口。
abstract final class AppUpdateFlow {
  static Future<void> run(
    BuildContext context, {
    AppUpdateService? service,
    AppInstaller installer = const AppInstaller(),
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final owned = service == null;
    final updater = service ?? AppUpdateService();
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
    );
    AppUpdateInfo? info;
    String? error;
    try {
      info = await updater.check(abis: await installer.supportedAbis());
    } on AppUpdateException catch (e) {
      error = e.message;
    } catch (_) {
      error = '检查更新失败，请稍后再试';
    }
    if (owned && info == null) updater.close();
    if (navigator.mounted) navigator.pop();
    if (!context.mounted) return;
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    if (info == null) {
      messenger.showSnackBar(const SnackBar(content: Text('已是最新版本')));
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          AppUpdateDialog(info: info!, service: updater, installer: installer),
    );
    if (owned) updater.close();
  }
}

enum _Phase { idle, downloading, ready, failed }

class AppUpdateDialog extends StatefulWidget {
  const AppUpdateDialog({
    super.key,
    required this.info,
    required this.service,
    this.installer = const AppInstaller(),
  });

  final AppUpdateInfo info;
  final AppUpdateService service;
  final AppInstaller installer;

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  static const _maxNotes = 1500;

  var _phase = _Phase.idle;
  var _received = 0;
  var _total = 0;
  String? _message;
  File? _apk;
  AppUpdateCancelToken? _cancel;

  bool get _canInstallInApp =>
      AppInstaller.supported && widget.info.apk != null;

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _download() async {
    final token = AppUpdateCancelToken();
    setState(() {
      _cancel = token;
      _phase = _Phase.downloading;
      _received = 0;
      _total = widget.info.apk?.size ?? 0;
      _message = null;
    });
    try {
      final dir = await widget.installer.downloadDirectory();
      await AppUpdateService.cleanup(dir);
      final file = await widget.service.download(
        widget.info,
        dir,
        cancel: token,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _apk = file;
        _phase = _Phase.ready;
      });
      await _install();
    } on AppUpdateException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = token.isCancelled ? _Phase.idle : _Phase.failed;
        _message = token.isCancelled ? null : e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _message = '下载失败，请稍后再试';
      });
    }
  }

  Future<void> _install() async {
    final apk = _apk;
    if (apk == null) return;
    if (!await widget.installer.canInstall()) {
      await widget.installer.openInstallSettings();
      if (!mounted) return;
      setState(() => _message = '请先允许「什锦铺」安装未知应用，返回后再点「安装」');
      return;
    }
    final started = await widget.installer.install(apk);
    if (!mounted) return;
    setState(
      () => _message = started ? '已打开系统安装器，按提示完成安装' : '无法打开系统安装器，请前往发布页手动下载',
    );
  }

  Future<void> _openReleasePage() async {
    var launched = false;
    try {
      launched = await launchUrl(
        Uri.parse(widget.info.release.pageUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!launched && mounted) {
      setState(() => _message = '无法打开链接');
    }
  }

  String _notes() {
    final notes = widget.info.release.notes;
    if (notes.isEmpty) return '暂无更新说明';
    return notes.length <= _maxNotes
        ? notes
        : '${notes.substring(0, _maxNotes)}…';
  }

  String _megabytes(int bytes) => (bytes / 1048576).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final downloading = _phase == _Phase.downloading;
    final progress = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;
    return PopScope(
      canPop: !downloading,
      child: AlertDialog(
        title: Text('发现新版本 ${widget.info.release.versionText}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前版本 ${AppBuildInfo.version}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text(_notes(), style: theme.textTheme.bodyMedium),
                if (downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: progress),
                  const SizedBox(height: 6),
                  Text(
                    _total > 0
                        ? '正在下载 ${_megabytes(_received)} / ${_megabytes(_total)} MB'
                        : '正在下载 ${_megabytes(_received)} MB',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _message!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _phase == _Phase.failed
                          ? theme.colorScheme.error
                          : null,
                    ),
                  ),
                ],
                if (AppInstaller.supported && widget.info.apk == null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '没有适配本机架构的安装包，请前往发布页查看。',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (downloading)
            TextButton(
              onPressed: () => _cancel?.cancel(),
              child: const Text('取消下载'),
            )
          else ...[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('稍后'),
            ),
            TextButton(
              onPressed: _openReleasePage,
              child: const Text('发布页'),
            ),
            if (_canInstallInApp)
              FilledButton(
                onPressed: _phase == _Phase.ready ? _install : _download,
                child: Text(
                  _phase == _Phase.ready
                      ? '安装'
                      : _phase == _Phase.failed
                      ? '重试'
                      : '下载并安装',
                ),
              ),
          ],
        ],
      ),
    );
  }
}
