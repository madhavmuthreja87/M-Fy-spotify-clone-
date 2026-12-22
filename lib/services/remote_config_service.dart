import 'package:firebase_remote_config/firebase_remote_config.dart';

class RemoteConfigService {
  RemoteConfigService._();

  static final RemoteConfigService instance = RemoteConfigService._();

  final FirebaseRemoteConfig _remoteConfig = FirebaseRemoteConfig.instance;

  Future<void> initialize() async {
    await _remoteConfig.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: const Duration(hours: 1),
      ),
    );

    await _remoteConfig.setDefaults({
      'latest_app_version': '1.2.0',
      'minimum_app_version': '1.0.0',
      'update_available': false,
      'force_update': false,
      'update_message': 'A new version of M-Fy is available!',
      'update_url': '',
    });

    await _remoteConfig.fetchAndActivate();
  }

  String get latestVersion => _remoteConfig.getString('latest_app_version');

  String get minimumVersion => _remoteConfig.getString('minimum_app_version');

  bool get updateAvailable => _remoteConfig.getBool('update_available');

  bool get forceUpdate => _remoteConfig.getBool('force_update');

  String get updateMessage => _remoteConfig.getString('update_message');

  String get updateUrl => _remoteConfig.getString('update_url');
}
