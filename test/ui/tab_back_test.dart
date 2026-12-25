import 'package:bodify/common/app_colors.dart';
import 'package:bodify/common_widget/fade_indexed_stack.dart';
import 'package:bodify/common_widget/tab_button.dart';
import 'package:bodify/core/app_locale.dart';
import 'package:bodify/view/main_tab/main_tab_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _secureStorage =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var appExits = 0;

  setUp(() async {
    appExits = 0;
    SharedPreferences.setMockInitialValues({});
    await LocaleController.instance.setLanguage(AppLanguage.vietnamese);
    // No session: every tab shows its error state, which is enough here.
    messenger.setMockMethodCallHandler(_secureStorage, (_) async => null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') appExits++;
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_secureStorage, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: const [BodifyColors.light]),
      home: const MainTabView(),
    ));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, int tab) async {
    await tester.tap(find.byType(TabButton).at(tab));
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  int current(WidgetTester tester) =>
      tester.widget<FadeIndexedStack>(find.byType(FadeIndexedStack)).index;

  testWidgets('Back walks the visited tabs, then leaves the app',
      (tester) async {
    await open(tester);
    await tap(tester, 2);
    await tap(tester, 4);
    await tap(tester, 1);

    for (final expected in [4, 2, 0]) {
      await back(tester);
      expect(current(tester), expected);
      expect(appExits, 0);
    }
    await back(tester);
    expect(appExits, 1);
  });

  testWidgets('hopping between two tabs does not pile up Back presses',
      (tester) async {
    await open(tester);
    for (final tab in [1, 2, 1, 2, 2]) {
      await tap(tester, tab);
    }
    await back(tester);
    expect(current(tester), 1);
    await back(tester);
    expect(current(tester), 0);
    expect(appExits, 0);
    await back(tester);
    expect(appExits, 1);
  });
}
