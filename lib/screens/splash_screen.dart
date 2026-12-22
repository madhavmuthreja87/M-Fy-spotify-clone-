import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import 'package:sf/screens/main_navigation.dart';
import 'package:sf/screens/onboarding_screen.dart';
import 'package:sf/services/remote_config_service.dart';
import 'package:sf/services/update_services.dart';
import 'package:sf/services/update_services.dart';

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);

  late final User? user;

  static const Color splashColor = Color(0xFF151515);

  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();

    user = FirebaseAuth.instance.currentUser;

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        statusBarBrightness: Brightness.dark,
      ),
    );
  }

  Future<void> _continueToApp() async {
    if (_checkingUpdate) return;
    _checkingUpdate = true;

    try {
      final available = await UpdateService.checkUpdate();

      if (!mounted) return;

      if (available) {
        final remote = RemoteConfigService.instance;

        await showDialog(
          context: context,
          barrierDismissible: !remote.forceUpdate,
          builder: (dialogContext) {
            bool downloading = false;
            double progress = 0;

            return StatefulBuilder(
              builder: (context, setDialogState) {
                return PopScope(
                  canPop: !remote.forceUpdate && !downloading,
                  child: AlertDialog(
                    title: const Text('M-Fy Update Available'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(remote.updateMessage),
                        const SizedBox(height: 12),
                        if (downloading) ...[
                          LinearProgressIndicator(value: progress),
                          const SizedBox(height: 8),
                          Text('${(progress * 100).toStringAsFixed(0)}%'),
                        ],
                      ],
                    ),
                    actions: [
                      if (!remote.forceUpdate && !downloading)
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('Later'),
                        ),
                      ElevatedButton(
                        onPressed: downloading
                            ? null
                            : () async {
                                setDialogState(() {
                                  downloading = true;
                                });

                                try {
                                  await UpdateService.downloadUpdate((value) {
                                    setDialogState(() {
                                      progress = value;
                                    });
                                  });
                                } catch (e) {
                                  setDialogState(() {
                                    downloading = false;
                                  });

                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Update failed: $e'),
                                    ),
                                  );
                                }
                              },
                        child: Text(
                          downloading ? 'Downloading...' : 'Update Now',
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      }

      if (!mounted) return;

      // Mandatory update: don't enter the app
      if (available && RemoteConfigService.instance.forceUpdate) {
        return;
      }
    } catch (e) {
      debugPrint('Update check error: $e');
    }

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            user == null ? const OnboardingScreen() : const MainNavigation(),
      ),
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: splashColor,
      extendBody: true,
      extendBodyBehindAppBar: true,
      body: SizedBox.expand(
        child: ColoredBox(
          color: splashColor,
          child: Center(
            child: Lottie.asset(
              'assets/animations/mfy-splash.json',
              controller: _c,
              width: 600,
              fit: BoxFit.contain,
              onLoaded: (composition) {
                _c
                  ..duration = const Duration(milliseconds: 1750)
                  ..forward().whenComplete(() {
                    if (mounted) {
                      _continueToApp();
                    }
                  });
              },
            ),
          ),
        ),
      ),
    );
  }
}
