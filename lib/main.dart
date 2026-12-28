
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import 'package:audio_service/audio_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'firebase_options.dart';

import 'package:sf/services/audio_handler.dart';
import 'package:sf/services/remote_config_service.dart';

import 'package:sf/providers/track_provider.dart';
import 'package:sf/providers/auth_provider.dart';
import 'package:sf/providers/sign_up_provider.dart';

import 'package:sf/screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  debugPrint('1. Starting Firebase');

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  debugPrint('2. Firebase initialized');

  // Firebase Performance
  await FirebasePerformance.instance
      .setPerformanceCollectionEnabled(true);

  // Firebase Analytics
  await FirebaseAnalytics.instance.logEvent(
    name: 'app_started',
  );

  // Firebase Crashlytics
  FlutterError.onError =
      FirebaseCrashlytics.instance.recordFlutterFatalError;

  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(
      error,
      stack,
      fatal: true,
    );
    return true;
  };

  // Initialize Remote Config
  try {
    await RemoteConfigService.instance.initialize();
    debugPrint('3. Remote Config initialized successfully');
  } catch (e) {
    debugPrint('Remote Config initialization failed: $e');
    // Continue launching the app with default values.
  }

  // Initialize Hive
  await Hive.initFlutter();

  await Hive.openBox('recentSongs');
  await Hive.openBox('likedSongs');
  await Hive.openBox('playlistBox');
  await Hive.openBox('mostPlayedBox');
  await Hive.openBox('downloadedSongs');
  await Hive.openBox('artistsBox');
  await Hive.openBox('listeningStatsBox');

  debugPrint('4. Hive initialized');

  // Notification permission
  if (!kIsWeb) {
    await Permission.notification.request();
  }

  // Initialize Audio Service
  final handler = await AudioService.init<MyAudioHandler>(
    builder: () => MyAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.sf.audio',
      androidNotificationChannelName: 'Playback',
      androidNotificationOngoing: true,
    ),
  );

  debugPrint('5. Audio service initialized');

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => TrackProvider(handler),
        ),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(),
        ),
        ChangeNotifierProvider(
          create: (_) => SignUpProvider(),
        ),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _updateDialogShown = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForUpdates();
    });
  }

  // Compare versions such as 1.2.0 and 1.2.1
  int _compareVersions(String current, String latest) {
    final currentParts = current.split('.').map(
      (e) => int.tryParse(e) ?? 0,
    ).toList();

    final latestParts = latest.split('.').map(
      (e) => int.tryParse(e) ?? 0,
    ).toList();

    final length = currentParts.length > latestParts.length
        ? currentParts.length
        : latestParts.length;

    for (int i = 0; i < length; i++) {
      final currentValue =
          i < currentParts.length ? currentParts[i] : 0;

      final latestValue =
          i < latestParts.length ? latestParts[i] : 0;

      if (latestValue > currentValue) return -1;
      if (latestValue < currentValue) return 1;
    }

    return 0;
  }

  Future<void> _checkForUpdates() async {
    if (!mounted || _updateDialogShown) return;

    try {
      final remoteConfig = RemoteConfigService.instance;

      // Get installed app version
      final packageInfo = await PackageInfo.fromPlatform();

      final currentVersion = packageInfo.version;
      final latestVersion = remoteConfig.latestVersion;
      final minimumVersion = remoteConfig.minimumVersion;

      debugPrint('========== APP UPDATE CHECK ==========');
      debugPrint('INSTALLED VERSION: $currentVersion');
      debugPrint('LATEST VERSION: $latestVersion');
      debugPrint('MINIMUM VERSION: $minimumVersion');

      // Compare versions
      final hasNewVersion =
          _compareVersions(currentVersion, latestVersion) < 0;

      final forceUpdate =
          _compareVersions(currentVersion, minimumVersion) < 0 ||
          remoteConfig.forceUpdate;

      final shouldShowUpdate =
          hasNewVersion || remoteConfig.updateAvailable;

      debugPrint('NEW VERSION AVAILABLE: $hasNewVersion');
      debugPrint('FORCE UPDATE: $forceUpdate');
      debugPrint('SHOW UPDATE: $shouldShowUpdate');

      if (!shouldShowUpdate && !forceUpdate) {
        debugPrint('APP IS UP TO DATE');
        return;
      }

      if (!mounted) return;

      _updateDialogShown = true;

      await showDialog(
        context: context,
        barrierDismissible: !forceUpdate,
        builder: (dialogContext) {
          return PopScope(
            canPop: !forceUpdate,
            child: AlertDialog(
              backgroundColor: const Color(0xFF202020),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              title: Row(
                children: const [
                  Icon(
                    Icons.system_update,
                    color: Color(0xFF1DB954),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Update Available',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
              content: Text(
                '${remoteConfig.updateMessage}\n\n'
                'Current version: $currentVersion\n'
                'Latest version: $latestVersion',
                style: const TextStyle(
                  color: Colors.white70,
                  height: 1.5,
                ),
              ),
              actions: [
                if (!forceUpdate)
                  TextButton(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                    },
                    child: const Text(
                      'Later',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1DB954),
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () async {
                    final url = remoteConfig.updateUrl.trim();

                    if (url.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Update link is not configured yet.',
                          ),
                        ),
                      );
                      return;
                    }

                    final uri = Uri.tryParse(url);

                    if (uri == null ||
                        (uri.scheme != 'https' &&
                         uri.scheme != 'http')) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Invalid update URL.'),
                        ),
                      );
                      return;
                    }

                    try {
                      final launched = await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );

                      if (!launched && mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not open update link.',
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      debugPrint('UPDATE URL ERROR: $e');
                    }
                  },
                  child: const Text('Update Now'),
                ),
              ],
            ),
          );
        },
      );
    } catch (e, stackTrace) {
      debugPrint('APP UPDATE CHECK ERROR: $e');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: SplashPage(),
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFF121212),
        brightness: Brightness.dark,
        appBarTheme: const AppBarTheme(
          systemOverlayStyle: SystemUiOverlayStyle.light,
        ),
      ),
      debugShowCheckedModeBanner: false,
    );
  }
}
