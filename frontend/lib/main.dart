import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:centria/theme/app_theme.dart';
import 'package:centria/screens/splash_screen.dart';
import 'package:centria/screens/homepage_screen.dart';
import 'package:centria/screens/app_shell.dart';
import 'package:centria/services/auth_state.dart';

import 'package:flutter/services.dart';

Future<void> _preloadUniversalIcons() async {
  // Preload MaterialIcons into memory so CanvasKit never encounters a missing glyph
  try {
    final materialLoader = FontLoader('MaterialIcons');
    ByteData? data;
    for (final path in [
      'assets/fonts/MaterialIcons-Regular.otf',
      'fonts/MaterialIcons-Regular.otf',
      'assets/fonts/MaterialIcons-Regular.ttf',
      'fonts/MaterialIcons-Regular.ttf',
    ]) {
      try {
        data = await rootBundle.load(path);
        if (data.lengthInBytes > 100000) break;
      } catch (_) {}
    }
    if (data != null) {
      materialLoader.addFont(Future.value(data));
      await materialLoader.load();
    }
  } catch (_) {}

  // Preload CupertinoIcons
  try {
    final cupertinoLoader = FontLoader('packages/cupertino_icons/CupertinoIcons');
    final data = await rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf');
    cupertinoLoader.addFont(Future.value(data));
    await cupertinoLoader.load();
  } catch (_) {}
}

void main() async {
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  await _preloadUniversalIcons();
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('centria_has_seen_splash');
  } catch (_) {}
  await AuthState().init();

  runApp(const CentriaApp());
}

class CentriaApp extends StatelessWidget {
  const CentriaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Centria — AI-Powered Company Operating System',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      initialRoute: '/splash',
      onGenerateRoute: (settings) {
        final raw = settings.name ?? '/';
        final uri = Uri.parse(raw);
        var path = uri.path.trim();
        if (path.endsWith('/') && path.length > 1) {
          path = path.substring(0, path.length - 1);
        }

        switch (path) {
          case '/dashboard':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'dashboard'),
            );
          case '/projects':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'projects'),
            );
          case '/tasks':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'tasks'),
            );
          case '/knowledge':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'knowledge'),
            );
          case '/approvals':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'approvals'),
            );
          case '/users':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'users'),
            );
          case '/departments':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'departments'),
            );
          case '/admin':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppShell(initialTab: 'admin'),
            );
          case '/login':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const HomepageScreen(openLoginOnLoad: true),
            );
          case '/splash':
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const SplashScreen(),
            );
          case '/':
          default:
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const HomepageScreen(),
            );
        }
      },
    );
  }
}
