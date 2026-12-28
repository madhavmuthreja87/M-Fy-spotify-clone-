
import 'package:flutter/foundation.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';

class RemoteConfigService {
  RemoteConfigService._();

  static final RemoteConfigService instance =
      RemoteConfigService._();

  final FirebaseRemoteConfig _remoteConfig =
      FirebaseRemoteConfig.instance;

  bool _initialized = false;

  // Initialize Remote Config
  Future<void> initialize() async {
    if (_initialized) return;

    try {
      debugPrint('========== REMOTE CONFIG INITIALIZATION ==========');

      // Configure fetch settings
      await _remoteConfig.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 10),

          // TESTING: Fetch immediately.
          // Change to Duration(hours: 1) before production.
          minimumFetchInterval: Duration.zero,
        ),
      );

      // Default values
      await _remoteConfig.setDefaults({
        'latest_app_version': '1.2.0',
        'minimum_app_version': '1.0.0',
        'update_available': false,
        'force_update': false,
        'update_message': 'A new version of M-Fy is available!',
        'update_url': '',
        'test_message': 'Hello from Firebase Remote Config!',
      });

      // Fetch and activate Firebase configuration
      final bool activated =
          await _remoteConfig.fetchAndActivate();

      _initialized = true;

      // Debug information
      debugPrint('REMOTE CONFIG ACTIVATED: $activated');
      debugPrint('REMOTE CONFIG FETCH STATUS: '
          '${_remoteConfig.lastFetchStatus}');

      debugPrint('LATEST VERSION: $latestVersion');
      debugPrint('MINIMUM VERSION: $minimumVersion');
      debugPrint('UPDATE AVAILABLE: $updateAvailable');
      debugPrint('FORCE UPDATE: $forceUpdate');
      debugPrint('UPDATE MESSAGE: $updateMessage');
      debugPrint('UPDATE URL: $updateUrl');
      debugPrint('TEST MESSAGE: $testMessage');

      debugPrint('========== REMOTE CONFIG COMPLETED ==========');
    } catch (e, stackTrace) {
      debugPrint('REMOTE CONFIG ERROR: $e');
      debugPrint('STACK TRACE: $stackTrace');

      rethrow;
    }
  }

  // Check initialization
  bool get isInitialized => _initialized;

  // Remote Config getters
  String get latestVersion =>
      _remoteConfig.getString('latest_app_version');

  String get minimumVersion =>
      _remoteConfig.getString('minimum_app_version');

  bool get updateAvailable =>
      _remoteConfig.getBool('update_available');

  bool get forceUpdate =>
      _remoteConfig.getBool('force_update');

  String get updateMessage =>
      _remoteConfig.getString('update_message');

  String get updateUrl =>
      _remoteConfig.getString('update_url');

  String get testMessage =>
      _remoteConfig.getString('test_message');

  // Fetch configuration again manually
  Future<bool> refresh() async {
    try {
      final activated = await _remoteConfig.fetchAndActivate();

      debugPrint('REMOTE CONFIG REFRESHED');
      debugPrint('LATEST VERSION: $latestVersion');
      debugPrint('TEST MESSAGE: $testMessage');

      return activated;
    } catch (e) {
      debugPrint('REMOTE CONFIG REFRESH ERROR: $e');
      return false;
    }
  }
}