import 'package:bodify/common/app_colors.dart';
import 'package:bodify/services/biometric_service.dart';
import 'package:bodify/view/login/biometric_lock_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';

class _FakeAuth extends Fake implements LocalAuthentication {
  LocalAuthExceptionCode? refuse;
  final scans = <bool>[];

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    scans.add(biometricOnly);
    if (refuse != null) throw LocalAuthException(code: refuse!);
    return true;
  }
}

/// Keeps a number in its State: losing it means the screens were rebuilt.
class _Workout extends StatefulWidget {
  const _Workout();
  @override
  State<_Workout> createState() => _WorkoutState();
}

class _WorkoutState extends State<_Workout> {
  int sets = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: TextButton(
          onPressed: () => setState(() => sets++),
          child: Text('sets $sets'),
        ),
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAuth auth;
  late DateTime clock;
  late BiometricService service;

  Future<void> start({required bool enabled}) async {
    FlutterSecureStorage.setMockInitialValues(
        enabled ? {'bodify.biometric_enabled': 'true'} : {});
    auth = _FakeAuth();
    clock = DateTime(2026, 12, 14, 8);
    service = BiometricService(auth: auth, now: () => clock);
    await service.load();
    addTearDown(() => WidgetsBinding.instance.removeObserver(service));
  }

  void away(Duration time) {
    service.didChangeAppLifecycleState(AppLifecycleState.paused);
    clock = clock.add(time);
    service.didChangeAppLifecycleState(AppLifecycleState.resumed);
  }

  Future<bool> stored() async =>
      await const FlutterSecureStorage()
          .read(key: 'bodify.biometric_enabled') ==
      'true';

  test('opens locked only when it was turned on', () async {
    await start(enabled: false);
    expect(service.locked, isFalse);
    await start(enabled: true);
    expect(service.locked, isTrue);
  });

  test('a scan unlocks, a dismissed or refused one does not', () async {
    await start(enabled: true);
    for (final (code, result) in [
      (LocalAuthExceptionCode.userCanceled, BiometricResult.cancelled),
      (LocalAuthExceptionCode.biometricLockout, BiometricResult.lockedOut),
      (LocalAuthExceptionCode.noCredentialsSet, BiometricResult.notEnrolled),
      (LocalAuthExceptionCode.deviceError, BiometricResult.failed),
    ]) {
      auth.refuse = code;
      expect(await service.unlock(), result);
      expect(service.locked, isTrue);
    }
    auth.refuse = null;
    expect(await service.unlock(), BiometricResult.success);
    expect(service.locked, isFalse);
  });

  test('turning it on or off takes a scan', () async {
    await start(enabled: false);
    auth.refuse = LocalAuthExceptionCode.userCanceled;
    await service.setEnabled(true);
    expect(service.enabled, isFalse);
    expect(await stored(), isFalse);

    auth.refuse = null;
    await service.setEnabled(true);
    expect(service.enabled, isTrue);
    expect(service.locked, isFalse);
    expect(await stored(), isTrue);

    auth.refuse = LocalAuthExceptionCode.userCanceled;
    await service.setEnabled(false);
    expect(service.enabled, isTrue);
    expect(await stored(), isTrue);

    auth.refuse = null;
    await service.setEnabled(false);
    expect(await stored(), isFalse);
    // On: the biometric itself. Off: the phone's PIN is enough.
    expect(auth.scans, [true, true, false, false]);
  });

  test('locks again after five minutes away, not before', () async {
    await start(enabled: true);
    await service.unlock();
    away(const Duration(minutes: 4, seconds: 59));
    expect(service.locked, isFalse);
    away(const Duration(minutes: 5));
    expect(service.locked, isTrue);
  });

  test('turning the clock back does not dodge the lock', () async {
    await start(enabled: true);
    await service.unlock();
    away(const Duration(hours: -1));
    expect(service.locked, isTrue);
  });

  test('never locks when it is off', () async {
    await start(enabled: false);
    away(const Duration(days: 1));
    expect(service.locked, isFalse);
  });

  test('signing out turns it off but keeps the cover until released',
      () async {
    await start(enabled: true);
    await service.forget();
    expect(service.enabled, isFalse);
    expect(await stored(), isFalse);
    expect(service.locked, isTrue);
    service.release();
    expect(service.locked, isFalse);
  });

  testWidgets('the lock covers the app and gives it back as it was',
      (tester) async {
    await start(enabled: true);
    await service.unlock();
    await tester.pumpWidget(MaterialApp(
      theme: buildBodifyTheme(Brightness.light),
      builder: (_, child) => BiometricLockGate(
          service: service, onUsePassword: () async {}, child: child!),
      home: const _Workout(),
    ));
    await tester.tap(find.text('sets 0'));
    await tester.pump();

    auth.refuse = LocalAuthExceptionCode.userCanceled;
    away(const Duration(minutes: 10));
    await tester.pumpAndSettle();
    expect(find.byType(BiometricLockView), findsOneWidget);
    await tester.tap(find.text('sets 1'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('sets 2'), findsNothing);

    auth.refuse = null;
    await tester.tap(find.byIcon(Icons.fingerprint));
    await tester.pumpAndSettle();
    expect(find.byType(BiometricLockView), findsNothing);
    expect(find.text('sets 1'), findsOneWidget);
  });

  testWidgets('back leaves a locked app instead of popping a hidden screen',
      (tester) async {
    await start(enabled: true);
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    expect(await service.didPopRoute(), isTrue);
    expect(calls, contains('SystemNavigator.pop'));
    await service.unlock();
    expect(await service.didPopRoute(), isFalse);
  });
}
