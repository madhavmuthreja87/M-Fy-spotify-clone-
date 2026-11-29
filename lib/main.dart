import 'package:audio_service/audio_service.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_performance/firebase_performance.dart';
import 'package:sf/providers/auth_provider.dart';
import 'package:sf/providers/sign_up_provider.dart';
import 'package:sf/screens/Sign_Up/sign_up_1_screen.dart';
import 'package:sf/screens/Sign_Up/sign_up_6_screen.dart';
import 'package:sf/screens/onboarding_screen.dart';
import 'package:sf/screens/Sign_Up/sign_up_5_screen.dart';

import 'firebase_options.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:provider/provider.dart';
import 'package:sf/screens/splash_screen.dart';
import 'package:sf/services/audio_handler.dart';
import 'package:sf/providers/track_provider.dart';
import 'package:sf/screens/home_screen.dart';
import 'package:sf/screens/library_screen.dart';

import 'package:sf/screens/search_screen.dart';
import 'package:sf/screens/downloads_screen.dart';
import 'package:sf/widgets/mini_player.dart';

import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  print("1. Starting Firebase");

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  print("2. Firebase initialized");

  await FirebasePerformance.instance.setPerformanceCollectionEnabled(true);

  await FirebaseAnalytics.instance.logEvent(name: 'test_analytics');

  // Flutter framework errors
  FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;

  // Async errors
  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };

  await Hive.initFlutter();
  await Hive.openBox("recentSongs");
  await Hive.openBox('likedSongs');
  await Hive.openBox("playlistBox");
  await Hive.openBox("mostPlayedBox");
  await Hive.openBox("downloadedSongs");
  await Hive.openBox("artistsBox");
  await Hive.openBox("listeningStatsBox");

  if (!kIsWeb) {
    await Permission.notification.request();
  }
  final handler = await AudioService.init<MyAudioHandler>(
    builder: () => MyAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.sf.audio',
      androidNotificationChannelName: 'Playback',
      androidNotificationOngoing: true,
    ),
  );
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => TrackProvider(handler)),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => SignUpProvider()),
      ],
      child: MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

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
