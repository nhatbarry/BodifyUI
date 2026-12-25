import 'package:bodify/common/app_colors.dart';
import 'package:bodify/common_widget/fade_indexed_stack.dart';
import 'package:bodify/common_widget/tab_button.dart';
import 'package:flutter/material.dart';

import '../../core/app_strings.dart';
import '../../core/perf.dart';
import '../../core/refresh_flags.dart';
import '../ai_coach/ai_coach_view.dart';
import '../home/home_view.dart';
import '../meal_planner/meal_diary_view.dart';
import '../profile/profile_view.dart';
import '../tracker/workout_tab_view.dart';

/// Five tabs, one job each: today, workout, nutrition, the coach, me.
///
/// Workout and nutrition used to share one "Tracker" tab behind a switch,
/// and the centre of the bar was a search button for browsing catalogs.
/// Exercise search now lives in the Workout tab's title bar and food search
/// in the food picker, where each is used.
class MainTabView extends StatefulWidget {
  const MainTabView({super.key});

  @override
  State<MainTabView> createState() => _MainTabViewState();
}

class _MainTabViewState extends State<MainTabView> {
  static const _home = 0, _workout = 1, _nutrition = 2, _coach = 3, _me = 4;

  int selectTab = _home;

  /// Tabs to go back through, latest last. Each tab appears at most once, so
  /// hopping between two tabs does not take as many Back presses to undo.
  final List<int> _tabHistory = [];

  // Built once and kept alive for the life of this screen, rather than a
  // fresh `HomeView()` swapped in on every tap. Rebuilding destroyed and
  // recreated the whole subtree on every switch, so each tab's initState()
  // re-ran and every one of its network calls fired again. IndexedStack keeps
  // all five mounted and just toggles which one paints.
  final _homeKey = GlobalKey<HomeViewState>();
  final _workoutKey = GlobalKey<WorkoutTabViewState>();
  final _diaryKey = GlobalKey<MealDiaryViewState>();
  final _profileKey = GlobalKey<ProfileViewState>();

  late final List<Widget> _tabs = [
    HomeView(
      key: _homeKey,
      onOpenWorkout: _selectWorkout,
      onOpenNutrition: () => _switchTo(_nutrition),
      onAddFood: () => _quickAdd(photo: false),
      onPhoto: () => _quickAdd(photo: true),
    ),
    WorkoutTabView(key: _workoutKey),
    _NutritionTab(diaryKey: _diaryKey),
    const AiCoachView(),
    ProfileView(key: _profileKey),
  ];

  @override
  void initState() {
    super.initState();
    Perf.instance.markHomeReady();
  }

  /// Tap to the frame that shows the new tab, for Settings -> Performance.
  void _switchTo(int tab) {
    if (tab == selectTab) {
      setState(() {});
      return;
    }
    final t = Perf.instance.timer('tab_switch');
    setState(() {
      _tabHistory
        ..remove(tab)
        ..remove(selectTab)
        ..add(selectTab);
      selectTab = tab;
    });
    t.done();
  }

  /// The system Back button: the previous tab, refreshed as a tap would.
  void _goBackToPreviousTab() {
    if (_tabHistory.isEmpty) return;
    final left = selectTab;
    switch (_tabHistory.last) {
      case _home:
        _selectHome();
      case _workout:
        _selectWorkout();
      case _me:
        _selectProfile();
      case final tab:
        _switchTo(tab);
    }
    // Going back is not a visit: the tab just left must not be next in line.
    setState(() => _tabHistory.remove(left));
  }

  void _selectHome() {
    if (RefreshFlags.homeActivity) {
      RefreshFlags.homeActivity = false;
      _homeKey.currentState?.refreshActivity();
    }
    if (RefreshFlags.homeProfile) {
      RefreshFlags.homeProfile = false;
      _homeKey.currentState?.refreshProfile();
    }
    // Health readings change without a network refresh flag, and today's
    // plan and diary are edited on the other tabs.
    _homeKey.currentState?.refreshHealth();
    _homeKey.currentState?.refreshToday();
    _switchTo(_home);
  }

  void _selectWorkout() {
    if (RefreshFlags.workoutTab) {
      RefreshFlags.workoutTab = false;
      _workoutKey.currentState?.refresh();
    }
    _switchTo(_workout);
  }

  void _selectProfile() {
    if (RefreshFlags.profileAchievements) {
      RefreshFlags.profileAchievements = false;
      _profileKey.currentState?.refresh();
    }
    _switchTo(_me);
  }

  /// Home's "Add food" / "Take photo": the diary on today, then its flow.
  void _quickAdd({required bool photo}) {
    _switchTo(_nutrition);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _diaryKey.currentState?.quickAdd(photo: photo);
    });
  }

  double _navigationHeight(List<String> labels) {
    final media = MediaQuery.of(context);
    final tabLabelWidth =
        (media.size.width - media.padding.horizontal - 16) / labels.length - 8;
    final style = TabButton.labelStyle(context);
    var labelHeight = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: TabButton.labelTextScaler(context),
      )..layout(maxWidth: tabLabelWidth);
      if (painter.height > labelHeight) labelHeight = painter.height;
      painter.dispose();
    }
    // Labels start 38 dp below the bar's top, under the icon. Keep the
    // ordinary 56 dp bar, then grow it for translated/scaled text.
    final required = (38 + labelHeight + 5).ceilToDouble();
    return required > kToolbarHeight ? required : kToolbarHeight;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final labels = [
      tr('nav_today'),
      tr('nav_workout'),
      tr('nav_nutrition'),
      tr('nav_coach'),
      tr('nav_me'),
    ];
    final navigationHeight = _navigationHeight(labels);

    return PopScope(
      // Only with no tab left to return to does Back leave the app.
      canPop: _tabHistory.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBackToPreviousTab();
      },
      child: Scaffold(
        backgroundColor: colors.surface,
        body: FadeIndexedStack(index: selectTab, children: _tabs),
        bottomNavigationBar: Container(
          // The surface colour is painted on a plain Container first and only
          // then is the inset reserved (via SafeArea) for the tappable row, so
          // the bar reaches the device's rounded bottom edge instead of
          // stopping short of the home-indicator / gesture-nav inset.
          decoration: BoxDecoration(color: colors.surface, boxShadow: const [
            BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, -2))
          ]),
          child: SafeArea(
            top: false,
            child: Material(
              color: colors.surface,
              child: SizedBox(
                height: navigationHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: TabButton(
                          icon: 'assets/img/home_tab.png',
                          selectIcon: 'assets/img/home_tab_select.png',
                          label: labels[_home],
                          isActive: selectTab == _home,
                          onTap: _selectHome,
                        ),
                      ),
                      Expanded(
                        child: TabButton(
                          iconData: Icons.fitness_center,
                          label: labels[_workout],
                          isActive: selectTab == _workout,
                          onTap: _selectWorkout,
                        ),
                      ),
                      Expanded(
                        child: TabButton(
                          iconData: Icons.restaurant_outlined,
                          label: labels[_nutrition],
                          isActive: selectTab == _nutrition,
                          onTap: () => _switchTo(_nutrition),
                        ),
                      ),
                      Expanded(
                        child: TabButton(
                          iconData: Icons.auto_awesome,
                          label: labels[_coach],
                          isActive: selectTab == _coach,
                          onTap: () => _switchTo(_coach),
                        ),
                      ),
                      Expanded(
                        child: TabButton(
                          icon: 'assets/img/profile_tab.png',
                          selectIcon: 'assets/img/profile_tab_select.png',
                          label: labels[_me],
                          isActive: selectTab == _me,
                          onTap: _selectProfile,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The diary as a tab of its own, with its history in the title bar.
class _NutritionTab extends StatelessWidget {
  final GlobalKey<MealDiaryViewState> diaryKey;

  const _NutritionTab({required this.diaryKey});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        titleSpacing: 20,
        title: Text(tr('nav_nutrition'),
            style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: tr('title_nutrition_history'),
            onPressed: () => diaryKey.currentState?.openHistory(),
            icon: Icon(Icons.bar_chart_rounded, color: colors.textPrimary),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(top: false, child: MealDiaryView(key: diaryKey)),
    );
  }
}
