import 'dart:io';

import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';

import 'remote_config_service.dart';
import '../utils/version_checker.dart';

class UpdateService {
  static Future<bool> checkUpdate() async {
    final remote = RemoteConfigService.instance;
    await remote.initialize();

    final info = await PackageInfo.fromPlatform();

    return VersionChecker.isUpdateAvailable(
          info.version,
          remote.latestVersion,
        ) ||
        remote.updateAvailable;
  }

  static Future<void> downloadUpdate(Function(double) onProgress) async {
    final remote = RemoteConfigService.instance;

    if (remote.updateUrl.isEmpty) {
      throw Exception('APK download URL missing');
    }

    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/mfy_latest.apk';

    await Dio().download(
      remote.updateUrl,
      path,
      deleteOnError: true,
      onReceiveProgress: (received, total) {
        if (total > 0) onProgress(received / total);
      },
    );

    if (!await File(path).exists() || await File(path).length() == 0) {
      throw Exception('APK download failed');
    }

    await OpenFilex.open(path, type: 'application/vnd.android.package-archive');
  }
}
