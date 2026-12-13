import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

import '../core/app_strings.dart';

enum BiometricResult {
  success,

  /// Dismissed by the user or the system: nothing to explain.
  cancelled,

  /// The phone has a sensor but no finger or face registered.
  notEnrolled,

  /// Too many wrong attempts; the sensor is off for a while.
  lockedOut,

  failed,
}

/// Opening the app with a fingerprint or a face.
///
/// No password is stored. The session is already on the device, in the
/// keystore; this only decides whether the screen holding it may be seen. It
/// keeps out somebody holding an unlocked phone, not a rooted one.
///
/// Registered as a binding observer by [load], before `runApp`: observers are
/// asked in order, and a locked app has to answer the back button before the
/// Navigator underneath pops one of its screens.
class BiometricService extends ChangeNotifier with WidgetsBindingObserver {
  BiometricService({
    LocalAuthentication? auth,
    FlutterSecureStorage storage = const FlutterSecureStorage(
      iOptions:
          IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    ),
    DateTime Function() now = DateTime.now,
  })  : _auth = auth ?? LocalAuthentication(),
        _storage = storage,
        _now = now;

  static final BiometricService instance = BiometricService();

  /// Long enough for the phone to go down between two sets.
  static const relockAfter = Duration(minutes: 5);

  static const _key = 'bodify.biometric_enabled';

  final LocalAuthentication _auth;
  final FlutterSecureStorage _storage;
  final DateTime Function() _now;

  bool _enabled = false;
  bool _locked = false;
  DateTime? _leftAt;

  bool get enabled => _enabled;
  bool get locked => _locked;

  /// Reads the setting and locks if it is on. Awaited before the first frame,
  /// so the app behind the lock is never drawn uncovered.
  Future<void> load() async {
    WidgetsBinding.instance.addObserver(this);
    try {
      _enabled = await _storage.read(key: _key) == 'true';
    } catch (_) {
      // The tokens live in the same store: if it cannot be read there is no
      // session to protect either.
      _enabled = false;
    }
    _locked = _enabled;
    notifyListeners();
  }

  /// Whether the phone has a sensor at all, enrolled or not.
  Future<bool> isAvailable() async {
    try {
      return await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  /// Turning it on or off both take a scan: whoever picks up an open phone
  /// must not be able to remove the lock.
  Future<BiometricResult> setEnabled(bool value) async {
    // On: the biometric itself has to work. Off: the phone's PIN will do, so
    // a broken sensor does not trap the setting.
    final result = await _scan(biometricOnly: value);
    if (result != BiometricResult.success) return result;
    try {
      if (value) {
        await _storage.write(key: _key, value: 'true');
      } else {
        await _storage.delete(key: _key);
      }
    } catch (_) {
      return BiometricResult.failed;
    }
    _enabled = value;
    notifyListeners();
    return result;
  }

  Future<BiometricResult> unlock() async {
    final result = await _scan(biometricOnly: false);
    if (result == BiometricResult.success) release();
    return result;
  }

  /// Called when the session ends. The cover stays until [release]: the
  /// signed-in screens are still underneath until the caller has navigated.
  Future<void> forget() async {
    _enabled = false;
    try {
      await _storage.delete(key: _key);
    } catch (_) {
      // Signing out must not fail over this.
    }
    notifyListeners();
  }

  void release() {
    if (!_locked) return;
    _locked = false;
    notifyListeners();
  }

  Future<BiometricResult> _scan({required bool biometricOnly}) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: tr('msg_biometric_reason'),
        biometricOnly: biometricOnly,
        sensitiveTransaction: false,
        authMessages: [
          AndroidAuthMessages(
            signInTitle: tr('title_biometric'),
            signInHint: '',
            cancelButton: tr('btn_cancel'),
          ),
        ],
      );
      return ok ? BiometricResult.success : BiometricResult.failed;
    } on LocalAuthException catch (e) {
      switch (e.code) {
        case LocalAuthExceptionCode.userCanceled:
        case LocalAuthExceptionCode.systemCanceled:
        case LocalAuthExceptionCode.timeout:
        case LocalAuthExceptionCode.authInProgress:
        case LocalAuthExceptionCode.userRequestedFallback:
          return BiometricResult.cancelled;
        case LocalAuthExceptionCode.noBiometricsEnrolled:
        case LocalAuthExceptionCode.noCredentialsSet:
          return BiometricResult.notEnrolled;
        case LocalAuthExceptionCode.temporaryLockout:
        case LocalAuthExceptionCode.biometricLockout:
          return BiometricResult.lockedOut;
        default:
          return BiometricResult.failed;
      }
    } catch (_) {
      return BiometricResult.failed;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _leftAt ??= _now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (!_enabled || _locked || left == null) return;
      final away = _now().difference(left);
      // Negative means the clock was moved back while the app was away.
      if (away >= relockAfter || away.isNegative) {
        _locked = true;
        notifyListeners();
      }
    }
  }

  // While locked, back leaves the app instead of reaching the hidden screens.
  @override
  Future<bool> didPopRoute() async {
    if (!_locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => _locked;

  @override
  void handleCommitBackGesture() {
    if (_locked) unawaited(SystemNavigator.pop());
  }
}

/// What to tell the user, or null when there is nothing to say.
String? biometricMessage(BiometricResult result) => switch (result) {
      BiometricResult.success || BiometricResult.cancelled => null,
      BiometricResult.notEnrolled => tr('error_biometric_not_enrolled'),
      BiometricResult.lockedOut => tr('error_biometric_locked_out'),
      BiometricResult.failed => tr('error_biometric_failed'),
    };
