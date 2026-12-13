import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'common/app_colors.dart';
import 'core/app_locale.dart';
import 'core/theme_controller.dart';
import 'services/auth_service.dart';
import 'services/biometric_service.dart';
import 'view/login/biometric_lock_view.dart';
import 'view/login/login_view.dart';
import 'view/main_tab/main_tab_view.dart';
import 'core/media_cache.dart';
import 'core/perf.dart';
import 'view/on_boarding/started_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Frame timings and time-to-first-frame for Settings -> Performance.
  Perf.instance.start();
  // Load the saved language and theme before the first frame so the app never
  // flashes the wrong one.
  await LocaleController.instance.load();
  await ThemeController.instance.load();
  await BiometricService.instance.load();
  // Not awaited: the first frame must not wait on a cache warm-up, it only
  // needs the database to be opening already by the time a screen asks.
  unawaited(MediaCache.warmUp());
  runApp(const MyApp());
}

/// Lets code outside the widget tree (a session found dead after the app
/// opened on it) move the user to the sign-in screens.
final GlobalKey<NavigatorState> rootNavigator = GlobalKey<NavigatorState>();

/// Replaces every screen with the sign-in ones, then lifts the biometric lock.
///
/// In that order and without a transition: the lock is what hides the
/// signed-in screens, so it may only go once they are gone.
Future<void> _showSignIn({bool login = false}) async {
  PageRoute<void> page(Widget child) => PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => child,
        transitionDuration: Duration.zero,
      );
  final navigator = rootNavigator.currentState;
  navigator?.pushAndRemoveUntil(page(const StartedView()), (route) => false);
  if (login) navigator?.push(page(const LoginView()));
  await WidgetsBinding.instance.endOfFrame;
  BiometricService.instance.release();
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds the whole tree when the language or theme changes, so every
    // screen picks it up without being individually subscribed.
    return AnimatedBuilder(
      animation: Listenable.merge(
        [LocaleController.instance, ThemeController.instance],
      ),
      builder: (context, _) {
        return MaterialApp(
          title: 'Bodify',
          navigatorKey: rootNavigator,
          debugShowCheckedModeBanner: false,
          locale: LocaleController.instance.locale,
          // Without these the framework's own copy - the date picker's
          // "Select date"/"Cancel"/"OK", the text-selection menu - stays
          // English no matter what `locale` says, because Material ships its
          // strings separately from the app's table.
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('vi'), Locale('en')],
          theme: buildBodifyTheme(Brightness.light),
          darkTheme: buildBodifyTheme(Brightness.dark),
          themeMode: ThemeController.instance.mode,
          builder: (context, child) => BiometricLockGate(
            service: BiometricService.instance,
            onUsePassword: () async {
              await AuthService.instance.logout();
              await _showSignIn(login: true);
            },
            child: child!,
          ),
          home: const AuthGate(),
        );
      },
    );
  }
}

/// Decides where the app opens: straight into the app for a user whose stored
/// session still works, otherwise onboarding.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late Future<bool> _bootstrap;

  @override
  void initState() {
    super.initState();
    _bootstrap = _restore();
  }

  Future<bool> _restore() async {
    try {
      AuthService.instance.onSessionLost = () => unawaited(_showSignIn());
      final user = await AuthService.instance.restoreSessionFast();
      if (user == null) {
        // No session, so nothing for the lock to guard.
        await BiometricService.instance.forget();
        BiometricService.instance.release();
      }
      return user != null;
    } catch (_) {
      // Offline or backend down: fall back to onboarding rather than hanging
      // on the splash screen.
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _bootstrap,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            backgroundColor: context.colors.surface,
            body: Center(
              child: CircularProgressIndicator(color: context.colors.primary1),
            ),
          );
        }

        return snapshot.data == true ? const MainTabView() : const StartedView();
      },
    );
  }
}
