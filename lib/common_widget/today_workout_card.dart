import 'package:flutter/material.dart';

import '../common/app_colors.dart';
import '../core/api_exception.dart';
import '../core/app_strings.dart';
import '../core/refresh_flags.dart';
import '../models/workout_plan_models.dart';
import '../models/workout_session_models.dart';
import '../services/workout_plan_service.dart';
import '../services/workout_session_service.dart';
import '../view/tracker/active_workout_view.dart';
import 'round_button.dart';

/// Home's first card: what today's plan asks for, and one tap to do it.
///
/// Before, starting today's workout took five steps (Tracker, Workout, pick
/// the plan, find today on a month grid, Start). The plan, the day and any
/// session already open are read here and the button does the rest. Editing
/// the day stays on the Workout tab, which [onOpenWorkout] switches to.
class TodayWorkoutCard extends StatefulWidget {
  final VoidCallback onOpenWorkout;

  /// A workout was started, finished or abandoned from here.
  final VoidCallback? onWorkoutChanged;

  const TodayWorkoutCard({
    super.key,
    required this.onOpenWorkout,
    this.onWorkoutChanged,
  });

  @override
  State<TodayWorkoutCard> createState() => TodayWorkoutCardState();
}

enum _State { loading, error, noPlan, noActivePlan, rest, empty, ready }

class TodayWorkoutCardState extends State<TodayWorkoutCard> {
  _State _state = _State.loading;
  WorkoutPlan? _plan;
  WorkoutDayDetail? _day;
  WorkoutSession? _session;
  Map<DateTime, CalendarEntry> _week = {};
  bool _busy = false;

  late DateTime _today = dateOnly(DateTime.now());

  DateTime get _monday => _today.subtract(Duration(days: _today.weekday - 1));

  @override
  void initState() {
    super.initState();
    reload();
    RefreshFlags.plans.addListener(reload);
  }

  @override
  void dispose() {
    RefreshFlags.plans.removeListener(reload);
    super.dispose();
  }

  Future<void> reload() async {
    _today = dateOnly(DateTime.now());
    try {
      final plans = await WorkoutPlanService.instance.listPlans();
      if (plans.isEmpty) return _set(_State.noPlan);
      final plan = plans.where((p) => p.isActive).firstOrNull;
      if (plan == null) return _set(_State.noActivePlan);

      final results = await Future.wait([
        WorkoutPlanService.instance.dayForDate(plan.planId, _today),
        WorkoutSessionService.instance.sessionForDate(_today),
        WorkoutPlanService.instance.calendar(
          planId: plan.planId,
          from: _monday,
          to: _monday.add(const Duration(days: 6)),
        ),
      ]);
      if (!mounted) return;
      final day = results[0] as WorkoutDayDetail?;
      _plan = plan;
      _day = day;
      _session = results[1] as WorkoutSession?;
      _week = {
        for (final e in results[2] as List<CalendarEntry>) dateOnly(e.date): e
      };
      if (day?.isRestDay ?? false) return _set(_State.rest);
      if (day == null || day.exercises.isEmpty) return _set(_State.empty);
      _set(_State.ready);
    } on ApiException {
      if (mounted && _state == _State.loading) _set(_State.error);
    }
  }

  void _set(_State state) {
    if (mounted) setState(() => _state = state);
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(e is ApiException ? e.message : '$e'),
    ));
  }

  /// Start, continue or reopen - whichever today's session needs.
  Future<void> _go() async {
    final day = _day;
    if (day == null || _busy) return;
    setState(() => _busy = true);
    try {
      var session = _session;
      if (session == null) {
        session = await WorkoutSessionService.instance.startSession(
          workoutDayId: day.workoutDayId,
          scheduledDate: _today,
        );
      } else if (!session.isActive) {
        session =
            await WorkoutSessionService.instance.reopenSession(session.sessionId);
      }
      RefreshFlags.workoutTab = true;
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.push<WorkoutSession>(
        context,
        MaterialPageRoute(builder: (_) => ActiveWorkoutView(session: session!)),
      );
      widget.onWorkoutChanged?.call();
      await reload();
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      _showError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      decoration: BoxDecoration(
        color: colors.primary1.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('title_today_workout').toUpperCase(),
                  style: TextStyle(
                    color: colors.primary1,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              TextButton(
                onPressed: widget.onOpenWorkout,
                child: Text('${tr('btn_whole_week')} ›',
                    style: TextStyle(
                        color: colors.primary1,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          ..._body(),
        ],
      ),
    );
  }

  List<Widget> _body() {
    final colors = context.colors;
    final message = TextStyle(color: colors.textSecondary, fontSize: 14);
    switch (_state) {
      case _State.loading:
        return [
          const SizedBox(height: 24),
          Center(
              child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: colors.primary1))),
          const SizedBox(height: 24),
        ];
      case _State.error:
        return [
          Text(tr('msg_today_load_failed'), style: message),
          TextButton(onPressed: reload, child: Text(tr('btn_retry'))),
        ];
      case _State.noPlan:
      case _State.noActivePlan:
        return [
          Text(tr('msg_no_plan_yet'), style: message),
          const SizedBox(height: 14),
          _button(tr('btn_create_plan'), widget.onOpenWorkout),
        ];
      case _State.rest:
        return [
          _title(),
          const SizedBox(height: 4),
          Text(tr('msg_rest_today'), style: message),
          const SizedBox(height: 14),
          _weekStrip(),
        ];
      case _State.empty:
        return [
          _title(),
          const SizedBox(height: 4),
          Text(tr('msg_nothing_planned_today'), style: message),
          const SizedBox(height: 14),
          _weekStrip(),
          const SizedBox(height: 14),
          _button(tr('btn_add_exercises'), widget.onOpenWorkout),
        ];
      case _State.ready:
        return _ready();
    }
  }

  Widget _title() => Text(
        _plan?.name ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.colors.textPrimary,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      );

  List<Widget> _ready() {
    final colors = context.colors;
    final exercises = _day!.exercises;
    final setCount =
        exercises.fold<int>(0, (sum, e) => sum + e.sets.length);
    final session = _session;

    final subtitle = [
      tr('label_n_exercises').replaceFirst('{n}', '${exercises.length}'),
      if (setCount > 0) tr('label_n_sets').replaceFirst('{n}', '$setCount'),
      if (session != null)
        tr('label_set_progress')
            .replaceFirst('{done}', '${session.summary.completedSetCount}')
            .replaceFirst('{total}', '${session.summary.setCount}'),
    ].join(' · ');

    final String action;
    if (session == null) {
      action = tr('btn_start_workout');
    } else if (session.isActive) {
      action = tr('btn_continue_workout');
    } else {
      action = tr('btn_train_again');
    }

    const shown = 3;
    return [
      _title(),
      const SizedBox(height: 2),
      Text(subtitle,
          style: TextStyle(color: colors.textSecondary, fontSize: 13)),
      const SizedBox(height: 12),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final e in exercises.take(shown))
            _chip(e.name ?? '#${e.exerciseId}', colors.textPrimary),
          if (exercises.length > shown)
            _chip('+${exercises.length - shown}', colors.textSecondary),
        ],
      ),
      const SizedBox(height: 14),
      _weekStrip(),
      const SizedBox(height: 14),
      _button(action, _busy ? null : _go),
    ];
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontSize: 12.5)),
      );

  Widget _button(String title, VoidCallback? onPressed) => SizedBox(
        height: 48,
        child: RoundButton(
          title: title,
          type: RoundButtonType.bgGradient,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          onPressed: onPressed,
        ),
      );

  /// Monday to Sunday: a dot for a training day, a grey one for a rest day,
  /// nothing for a date with no plan. Today is ringed.
  Widget _weekStrip() {
    final colors = context.colors;
    const keys = [
      'dow_mon', 'dow_tue', 'dow_wed', 'dow_thu', 'dow_fri', 'dow_sat', 'dow_sun'
    ];
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Builder(builder: (context) {
              final date = _monday.add(Duration(days: i));
              final entry = _week[date];
              final isToday = date == _today;
              final Color dot = entry == null
                  ? Colors.transparent
                  : entry.isRestDay
                      ? colors.textSecondary.withValues(alpha: 0.35)
                      : colors.primary1;
              return Column(
                children: [
                  Text(tr(keys[i]),
                      style: TextStyle(
                        color: isToday ? colors.textPrimary : colors.textSecondary,
                        fontSize: 11,
                        fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                      )),
                  const SizedBox(height: 5),
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                      border: entry == null
                          ? Border.all(
                              color: colors.textSecondary.withValues(alpha: 0.3))
                          : null,
                      boxShadow: isToday
                          ? [
                              BoxShadow(
                                  color: colors.primary1.withValues(alpha: 0.45),
                                  spreadRadius: 3)
                            ]
                          : null,
                    ),
                  ),
                ],
              );
            }),
          ),
      ],
    );
  }
}
