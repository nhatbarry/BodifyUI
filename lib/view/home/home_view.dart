import 'dart:async';
import 'dart:math' as math;

import 'package:bodify/common_widget/round_button.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../common/app_colors.dart';
import '../../core/api_exception.dart';
import '../../core/app_strings.dart';
import '../../models/body_metric.dart';
import '../../models/health_models.dart';
import '../../models/profile.dart';
import '../../common_widget/latest_workout_section.dart' show HistoryRange;
import '../../services/home_service.dart';
import '../../services/body_metric_service.dart';
import '../../services/health_sync_service.dart';
import '../../services/profile_service.dart';
import '../body_metrics/bmi_view.dart';
import '../../common_widget/activity_progress_card.dart';
import '../../common_widget/today_nutrition_card.dart';
import '../../common_widget/today_workout_card.dart';

class HomeView extends StatefulWidget {
  /// Switch to the Workout / Nutrition tabs, and open the diary's add-food
  /// or photo flow on today.
  final VoidCallback onOpenWorkout;
  final VoidCallback onOpenNutrition;
  final VoidCallback onAddFood;
  final VoidCallback onPhoto;

  const HomeView({
    super.key,
    required this.onOpenWorkout,
    required this.onOpenNutrition,
    required this.onAddFood,
    required this.onPhoto,
  });

  @override
  HomeViewState createState() => HomeViewState();
}

/// Public so [MainTabView] can hold a key and call [refreshActivity] when the
/// Home tab is tapped, rather than tearing the whole screen down and rebuilding
/// it - which was the old, accidental way this screen ever picked up a workout
/// just finished elsewhere in the app.
class HomeViewState extends State<HomeView> {
  final _activityKey = GlobalKey<ActivityProgressCardState>();
  final _workoutKey = GlobalKey<TodayWorkoutCardState>();
  final _nutritionKey = GlobalKey<TodayNutritionCardState>();

  /// The intraday heart-rate chart, opened by tapping the heart-rate tile.
  bool _showHeartChart = false;

  /// Today's two cards: the plan or diary may have changed on another tab.
  void refreshToday() {
    _workoutKey.currentState?.reload();
    _nutritionKey.currentState?.reload();
  }

  BodyMetric? _latestMetric;
  Profile? _profile;
  bool _metricLoading = false;

  void refreshActivity() => _activityKey.currentState?.reload();

  /// The greeting reads `_profile?.name`, loaded once in [initState]. Editing
  /// the name happens on a screen reached through the Profile tab, which has
  /// no path back through here to say so - see RefreshFlags.homeProfile.
  void refreshProfile() => _loadProfile();

  /// One `/home` request for the profile, weigh-in, activity grid and the
  /// week's workouts; each loader below then finds its part already there.
  void _primeHome() {
    final today = DateTime.now();
    HomeService.instance.prime(
      historyFrom: today.subtract(Duration(days: HistoryRange.week.days - 1)),
      historyTo: today,
    );
  }

  @override
  void initState() {
    super.initState();
    _primeHome();
    _loadLatestMetric();
    _loadProfile();
    _loadHealth();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await ProfileService.instance.get();
      if (mounted) setState(() => _profile = profile);
    } on ApiException {
      // The greeting falls back to a neutral one; the rest of the screen is
      // unaffected by not knowing the name.
    }
  }

  Future<void> _loadLatestMetric() async {
    if (!mounted || _metricLoading) return;
    setState(() {
      _metricLoading = true;
    });
    try {
      final metric = await BodyMetricService.instance.latest();
      if (mounted) setState(() => _latestMetric = metric);
    } catch (_) {
      // The BMI tile shows a dash; pulling to refresh tries again.
    } finally {
      if (mounted) setState(() => _metricLoading = false);
    }
  }

  Future<void> _openBmi() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const BmiView()),
    );
    // Recording or deleting a measurement changes what the card should show.
    _loadLatestMetric();
  }

  /// Index of the heart-rate point whose tooltip is showing, if any.
  List<int> showingTooltipOnSpots = [];

  HealthToday? _health;
  bool _healthBusy = false;
  bool _healthLoading = false;
  bool _healthError = false;

  /// Reads today from Health Connect for the card, then pushes the unsent
  /// days to the backend. The card does not wait on the upload.
  Future<void> _loadHealth() async {
    if (!mounted || _healthLoading) return;
    setState(() {
      _healthLoading = true;
      _healthError = false;
    });
    try {
      final today = await HealthSyncService.instance.today();
      if (!mounted) return;
      setState(() {
        _health = today;
        showingTooltipOnSpots.clear();
      });
      if (today.access == HealthAccess.granted) {
        unawaited(HealthSyncService.instance.sync().catchError((_) {
          // The phone still holds the data; the next open retries.
        }));
      }
    } catch (_) {
      // A read failure is not a permission denial. Keep any previous readings
      // and offer a retry instead of sending the user through permissions.
      if (mounted) setState(() => _healthError = true);
    } finally {
      if (mounted) setState(() => _healthLoading = false);
    }
  }

  /// Home tab re-selected: steps have moved on since the screen was built.
  void refreshHealth() => _loadHealth();

  Future<void> _connectHealth() async {
    if (!mounted || _healthBusy) return;
    setState(() => _healthBusy = true);
    try {
      if (_health?.access == HealthAccess.notInstalled) {
        await HealthSyncService.instance.install();
      } else if (!await HealthSyncService.instance.connect() && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('msg_health_denied'))));
      }
      await _loadHealth();
    } catch (_) {
      if (mounted) {
        setState(() => _healthError = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('msg_health_load_failed'))),
        );
      }
    } finally {
      if (mounted) setState(() => _healthBusy = false);
    }
  }

  /// Heart rate as chart points: x in minutes since midnight. A watch logging
  /// every second during a workout hands over thousands of samples, so they
  /// are averaged into 5-minute buckets - at most 288 points for a whole day,
  /// which is more than a card this wide can show anyway.
  List<FlSpot> _heartRateSpots() {
    final samples = _health?.heartRate ?? const <HeartRateSample>[];
    final buckets = <int, List<int>>{};
    for (final s in samples) {
      final minute = s.time.hour * 60 + s.time.minute;
      buckets.putIfAbsent(minute ~/ 5, () => []).add(s.bpm);
    }
    final keys = buckets.keys.toList()..sort();
    return [
      for (final k in keys)
        FlSpot(
          k * 5.0,
          buckets[k]!.reduce((a, b) => a + b) / buckets[k]!.length,
        ),
    ];
  }

  static String _clock(double minutes) {
    final m = minutes.round();
    return '${(m ~/ 60).toString().padLeft(2, '0')}:'
        '${(m % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _refreshHome() async {
    _primeHome();
    await Future.wait([
      _loadProfile(),
      _loadLatestMetric(),
      _loadHealth(),
      _activityKey.currentState?.reload() ?? Future<void>.value(),
      _workoutKey.currentState?.reload() ?? Future<void>.value(),
      _nutritionKey.currentState?.reload() ?? Future<void>.value(),
    ]);
  }

  /// "Hôm nay, 22/12" over the greeting.
  String get _dateLine {
    final now = DateTime.now();
    return '${tr('title_today')}, '
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final type = Theme.of(context).textTheme;
    final spots = _heartRateSpots();
    final name = _profile?.name;

    return Scaffold(
      backgroundColor: colors.surface,
      // Keep scrolled content out of the status bar and display cutout.
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _refreshHome,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _dateLine,
                            style: type.bodyMedium
                                ?.copyWith(color: colors.textSecondary),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            name == null || name.trim().isEmpty
                                ? tr('label_bodify_user')
                                : tr('label_greeting').replaceFirst('{name}', name),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.titleLarge?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 18),
                          TodayWorkoutCard(
                            key: _workoutKey,
                            onOpenWorkout: widget.onOpenWorkout,
                            onWorkoutChanged: refreshActivity,
                          ),
                          const SizedBox(height: 16),
                          TodayNutritionCard(
                            key: _nutritionKey,
                            onOpenDiary: widget.onOpenNutrition,
                            onAddFood: widget.onAddFood,
                            onPhoto: widget.onPhoto,
                          ),
                          const SizedBox(height: 16),
                          _healthTiles(spots),
                          if (_health?.access != HealthAccess.granted ||
                              _healthError) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: colors.surfaceVariant,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: _heartRateCaption(_health?.today),
                            ),
                          ],
                          if (_showHeartChart && spots.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                              decoration: BoxDecoration(
                                color: colors.surfaceVariant,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _heartRateCaption(_health?.today),
                                  const SizedBox(height: 12),
                                  _heartRateChart(spots),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),
                          ActivityProgressCard(key: _activityKey),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            height: MediaQuery.paddingOf(context).top,
            width: double.infinity,
            color: colors.surface,
          ),
        ],
      ),
    );
  }

  /// Steps, distance, heart rate and BMI in one row of small tiles. They are
  /// glanced at, not studied: the heart-rate tile opens the day's chart and
  /// the BMI tile the measurements screen.
  Widget _healthTiles(List<FlSpot> spots) {
    final today = _health?.today;
    final bmi = _latestMetric?.bmi;
    final tiles = [
      _tile(
        today?.steps?.toString(),
        tr('label_steps'),
      ),
      _tile(
        today?.distanceM == null
            ? null
            : '${(today!.distanceM! / 1000).toStringAsFixed(1)} km',
        tr('label_distance'),
      ),
      _tile(
        spots.isEmpty ? null : '${_health!.heartRate.last.bpm}',
        tr('label_heart_rate'),
        onTap: spots.isEmpty
            ? null
            : () => setState(() => _showHeartChart = !_showHeartChart),
        selected: _showHeartChart,
      ),
      _tile(
        bmi?.toStringAsFixed(1),
        tr('label_bmi_short'),
        onTap: _openBmi,
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final large = MediaQuery.textScalerOf(context).scale(14) > 19;
      final columns = constraints.maxWidth < 320 || large ? 2 : 4;
      const gap = 8.0;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final t in tiles) SizedBox(width: width, child: t)],
      );
    });
  }

  Widget _tile(String? value, String label,
      {VoidCallback? onTap, bool selected = false}) {
    final colors = context.colors;
    return Material(
      color: selected
          ? colors.primary1.withValues(alpha: 0.15)
          : colors.surfaceVariant,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value ?? '–',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: value == null ? colors.textSecondary : colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heartRateChart(List<FlSpot> spots) {
    final colors = context.colors;
    final bar = LineChartBarData(
      showingIndicators: showingTooltipOnSpots,
      spots: spots,
      isCurved: true,
      preventCurveOverShooting: true,
      barWidth: 3,
      belowBarData: BarAreaData(
        show: true,
        gradient: LinearGradient(
          colors: [
            colors.primary2.withValues(alpha: 0.3),
            colors.primary1.withValues(alpha: 0.03),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      dotData: const FlDotData(show: false),
      gradient: LinearGradient(colors: colors.primaryGradient),
    );

    // The chart lives below the caption so it never intercepts the Health
    // Connect button or paints a tooltip over a permission explanation.
    return Semantics(
      label: '${tr('label_heart_rate')}. '
          '${tr('label_hr_range').replaceAll('{min}', '${_health?.today?.heartRateMin ?? '–'}').replaceAll('{max}', '${_health?.today?.heartRateMax ?? '–'}')}',
      child: SizedBox(
        height: 120,
        child: LineChart(
          LineChartData(
            showingTooltipIndicators: [
              for (final index in showingTooltipOnSpots)
                if (index < spots.length)
                  ShowingTooltipIndicators([LineBarSpot(bar, 0, spots[index])]),
            ],
            lineTouchData: LineTouchData(
              handleBuiltInTouches: false,
              touchCallback: (event, response) {
                if (event is! FlTapUpEvent ||
                    response?.lineBarSpots?.isEmpty != false) {
                  return;
                }
                setState(() {
                  showingTooltipOnSpots = [
                    response!.lineBarSpots!.first.spotIndex
                  ];
                });
              },
              getTouchedSpotIndicator: (barData, indexes) => [
                for (final _ in indexes)
                  TouchedSpotIndicatorData(
                    FlLine(color: colors.textSecondary),
                    FlDotData(
                      getDotPainter: (spot, percent, barData, index) =>
                          FlDotCirclePainter(
                        radius: 3,
                        color: colors.surface,
                        strokeWidth: 3,
                        strokeColor: colors.primary1,
                      ),
                    ),
                  ),
              ],
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => colors.primary2,
                tooltipBorderRadius: BorderRadius.circular(12),
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipItems: (touched) => [
                  for (final spot in touched)
                    LineTooltipItem(
                      '${_clock(spot.x)} · ${spot.y.round()} ${tr('unit_bpm')}',
                      TextStyle(
                        color: colors.onPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            lineBarsData: [bar],
            minY: spots.map((e) => e.y).reduce(math.min) - 15,
            maxY: spots.map((e) => e.y).reduce(math.max) + 25,
            titlesData: const FlTitlesData(show: false),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
          ),
        ),
      ),
    );
  }

  Widget _heartRateCaption(HealthDay? today) {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: colors.textSecondary,
        );
    final access = _health?.access;
    if (_healthBusy || _healthLoading) {
      return Semantics(
        liveRegion: true,
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(tr('msg_loading'), style: style)),
          ],
        ),
      );
    }
    if (_healthError) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('msg_health_load_failed'), style: style),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _loadHealth,
            style: TextButton.styleFrom(
              foregroundColor: colors.textPrimary,
              minimumSize: const Size(48, 48),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 20),
            label: Text(tr('btn_retry')),
          ),
        ],
      );
    }
    if (access == HealthAccess.unavailable) {
      return Text(tr('msg_health_unavailable'), style: style);
    }
    if (access == HealthAccess.notInstalled ||
        access == HealthAccess.notGranted) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('msg_health_permission'), style: style),
          const SizedBox(height: 12),
          RoundButton(
            title: tr(access == HealthAccess.notInstalled
                ? 'btn_install_health'
                : 'btn_connect_health'),
            fontSize: 14,
            fontWeight: FontWeight.w600,
            onPressed: _connectHealth,
          ),
        ],
      );
    }
    if (today?.heartRateMin == null) {
      return Text(tr('msg_no_heart_rate'), style: style);
    }
    return Text(
      tr('label_hr_range')
          .replaceAll('{min}', '${today!.heartRateMin}')
          .replaceAll('{max}', '${today.heartRateMax}'),
      style: style,
    );
  }


}
