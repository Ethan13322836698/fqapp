import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/app_update.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final apkBytes = utf8.encode('pretend this is an apk');
  final apkSha = sha256.convert(apkBytes).toString();

  Map<String, dynamic> releaseJson({
    String tag = 'v1.0.208',
    String? digest,
    bool withSums = true,
  }) => {
    'tag_name': tag,
    'html_url': 'https://github.com/o/r/releases/tag/$tag',
    'body': '修复若干问题',
    'assets': [
      {
        'name': 'app-arm64-v8a-release.apk',
        'browser_download_url': 'https://dl.test/arm64.apk',
        'size': apkBytes.length,
        'digest': ?digest,
      },
      if (withSums)
        {
          'name': 'SHA256SUMS',
          'browser_download_url': 'https://dl.test/SHA256SUMS',
          'size': 100,
        },
    ],
  };

  group('版本解析与比较', () {
    test('从 tag 与应用版本串里取三段版本号', () {
      expect(AppUpdateService.parseVersion('v1.0.208'), [1, 0, 208]);
      expect(AppUpdateService.parseVersion('1.0.207 (213)'), [1, 0, 207]);
      expect(AppUpdateService.parseVersion('preview'), isNull);
    });

    test('逐段数值比较，不是字符串比较', () {
      int cmp(String a, String b) => AppUpdateService.compareVersions(
        AppUpdateService.parseVersion(a)!,
        AppUpdateService.parseVersion(b)!,
      );
      expect(cmp('1.0.208', '1.0.207'), greaterThan(0));
      expect(cmp('1.0.9', '1.0.10'), lessThan(0));
      expect(cmp('1.1.0', '1.0.999'), greaterThan(0));
      expect(cmp('1.0.207', '1.0.207'), 0);
    });

    test('按 ABI 优先级挑安装包，x86 没有匹配', () {
      expect(
        AppUpdateService.apkNameForAbis(['arm64-v8a', 'armeabi-v7a']),
        'app-arm64-v8a-release.apk',
      );
      expect(
        AppUpdateService.apkNameForAbis(['x86_64', 'armeabi-v7a']),
        'app-armeabi-v7a-release.apk',
      );
      expect(AppUpdateService.apkNameForAbis(['x86_64', 'x86']), isNull);
      expect(AppUpdateService.apkNameForAbis(const []), isNull);
    });

    test('解析 SHA256SUMS 的文本模式与二进制模式', () {
      final sums = '${'a' * 64}  other.zip\n${'B' * 64} *app.apk\n';
      expect(AppUpdateService.checksumFor(sums, 'app.apk'), 'b' * 64);
      expect(AppUpdateService.checksumFor(sums, 'other.zip'), 'a' * 64);
      expect(AppUpdateService.checksumFor(sums, 'missing'), isNull);
    });
  });

  group('检查更新', () {
    AppUpdateService serviceFor(
      Map<String, dynamic> json, {
      int status = 200,
      String current = '1.0.207 (213)',
    }) => AppUpdateService(
      currentVersion: current,
      client: MockClient((request) async {
        expect(request.url.host, 'api.github.com');
        expect(request.url.path, endsWith('/releases/latest'));
        return http.Response(jsonEncode(json), status);
      }),
    );

    test('有更高版本时返回匹配 ABI 的安装包', () async {
      final info = await serviceFor(
        releaseJson(),
      ).check(abis: ['arm64-v8a', 'armeabi-v7a']);
      expect(info, isNotNull);
      expect(info!.release.versionText, '1.0.208');
      expect(info.apk?.name, 'app-arm64-v8a-release.apk');
      expect(info.checksums?.name, 'SHA256SUMS');
    });

    test('已是最新或更旧时返回 null', () async {
      expect(await serviceFor(releaseJson(tag: 'v1.0.207')).check(), isNull);
      expect(await serviceFor(releaseJson(tag: 'v1.0.100')).check(), isNull);
    });

    test('设备没有匹配 ABI 时仍报告新版本，但不带安装包', () async {
      final info = await serviceFor(releaseJson()).check(abis: ['x86_64']);
      expect(info, isNotNull);
      expect(info!.apk, isNull);
    });

    test('限流与服务端错误给出可读提示', () async {
      await expectLater(
        serviceFor({}, status: 403).check(),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            contains('频繁'),
          ),
        ),
      );
      await expectLater(
        serviceFor({}, status: 500).check(),
        throwsA(isA<AppUpdateException>()),
      );
    });

    test('tag 不是版本号时报错', () async {
      await expectLater(
        serviceFor(releaseJson(tag: 'preview')).check(),
        throwsA(isA<AppUpdateException>()),
      );
    });
  });

  group('下载与校验', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('app_update_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    AppUpdateService downloader({
      required String sums,
      List<int>? apk,
    }) => AppUpdateService(
      client: MockClient.streaming((request, _) async {
        final url = request.url.toString();
        if (url.endsWith('SHA256SUMS')) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(sums)),
            200,
          );
        }
        final body = apk ?? apkBytes;
        return http.StreamedResponse(
          Stream.value(body),
          200,
          contentLength: body.length,
        );
      }),
    );

    Future<AppUpdateInfo> infoWith({String? digest, bool withSums = true}) async {
      final service = AppUpdateService(
        currentVersion: '1.0.0',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode(releaseJson(digest: digest, withSums: withSums)),
            200,
          ),
        ),
      );
      return (await service.check(abis: ['arm64-v8a']))!;
    }

    test('校验通过后落盘并回报进度', () async {
      final info = await infoWith();
      var last = 0;
      final file = await downloader(
        sums: '$apkSha  app-arm64-v8a-release.apk\n',
      ).download(info, dir, onProgress: (received, _) => last = received);
      expect(await file.readAsBytes(), apkBytes);
      expect(last, apkBytes.length);
      expect(dir.listSync().whereType<File>().map((f) => f.path), [file.path]);
    });

    test('校验值不一致时报错并且不留文件', () async {
      final info = await infoWith();
      await expectLater(
        downloader(
          sums: '${'0' * 64}  app-arm64-v8a-release.apk\n',
        ).download(info, dir),
        throwsA(isA<AppUpdateException>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('SHA256SUMS 缺失时退回资产自带的 digest', () async {
      final info = await infoWith(digest: 'sha256:$apkSha', withSums: false);
      final file = await downloader(sums: '').download(info, dir);
      expect(await file.readAsBytes(), apkBytes);
    });

    test('拿不到任何校验值时拒绝下载', () async {
      final info = await infoWith(withSums: false);
      await expectLater(
        downloader(sums: '').download(info, dir),
        throwsA(isA<AppUpdateException>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('取消下载会中止并清掉半成品', () async {
      final info = await infoWith();
      final cancel = AppUpdateCancelToken()..cancel();
      await expectLater(
        downloader(
          sums: '$apkSha  app-arm64-v8a-release.apk\n',
        ).download(info, dir, cancel: cancel),
        throwsA(isA<AppUpdateException>()),
      );
      expect(dir.listSync(), isEmpty);
    });
  });
}
