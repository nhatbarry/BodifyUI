import 'package:flutter/material.dart';

import '../../common/app_colors.dart';
import '../../common_widget/round_button.dart';
import '../../core/api_exception.dart';
import '../../core/app_strings.dart';
import '../../core/refresh_flags.dart';
import '../../models/workout_plan_models.dart';
import '../../services/workout_plan_service.dart';
import '../exercise/exercise_explorer_view.dart';
import 'schedule_calendar_view.dart';
import 'schedule_list_view.dart';

/// The Workout tab: the plan being followed, opened straight onto this week.
///
/// It used to open on a list of plans, so every visit began by picking the
/// one plan the user was already following. Now the active plan is shown at
/// once; its name in the title opens the switcher, which also leads to the
/// full plan list for renaming and deleting. Exercise search sits in the
/// title bar, where the centre button of the old navigation used to send it.
class WorkoutTabView extends StatefulWidget {
  const WorkoutTabView({super.key});

  @override
  State<WorkoutTabView> createState() => WorkoutTabViewState();
}

class WorkoutTabViewState extends State<WorkoutTabView> {
  /// A new key per plan, so switching plans starts a fresh calendar rather
  /// than keeping the previous plan's dates in the same state object.
  var _calendarKey = GlobalKey<ScheduleCalendarViewState>();
  int? _calendarPlanId;

  List<WorkoutPlan> _plans = [];
  WorkoutPlan? _plan;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    RefreshFlags.plans.addListener(_onPlansChanged);
  }

  @override
  void dispose() {
    RefreshFlags.plans.removeListener(_onPlansChanged);
    super.dispose();
  }

  void _onPlansChanged() {
    _load();
    _calendarKey.currentState?.reload();
  }

  /// Re-reads the plans and the calendar - the tab was selected again.
  void refresh() => _onPlansChanged();

  Future<void> _load() async {
    try {
      final plans = await WorkoutPlanService.instance.listPlans();
      if (!mounted) return;
      final active = plans.where((p) => p.isActive).firstOrNull;
      final current = plans.where((p) => p.planId == _plan?.planId).firstOrNull;
      setState(() {
        _plans = plans;
        // The plan being followed; failing that, the one already on screen;
        // failing that, the first.
        _plan = active ?? current ?? plans.firstOrNull;
        _loading = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e is ApiException ? e.message : '$e')));
  }

  Future<void> _createPlan() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const PlanNameDialog(),
    );
    if (name == null || name.isEmpty) return;
    try {
      final plan = await WorkoutPlanService.instance.createPlan(name);
      // A new plan made from here is the one the user means to follow.
      await WorkoutPlanService.instance.setActive(plan.planId, true);
      RefreshFlags.markPlansChanged();
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _switchTo(WorkoutPlan plan) async {
    if (plan.planId == _plan?.planId && plan.isActive) return;
    setState(() => _plan = plan);
    try {
      if (!plan.isActive) {
        await WorkoutPlanService.instance.setActive(plan.planId, true);
      }
      RefreshFlags.markPlansChanged();
    } catch (e) {
      _showError(e);
      _load();
    }
  }

  Future<void> _managePlans() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: context.colors.surface,
          appBar: AppBar(
            backgroundColor: context.colors.surface,
            elevation: 0,
            centerTitle: true,
            iconTheme: IconThemeData(color: context.colors.textPrimary),
            title: Text(tr('title_your_plans'),
                style: TextStyle(
                    color: context.colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
          ),
          body: const ScheduleListView(),
        ),
      ),
    );
    _onPlansChanged();
  }

  Future<void> _openPlanSheet() async {
    final colors = context.colors;
    final action = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final p in _plans)
                ListTile(
                  leading: Icon(
                    p.planId == _plan?.planId
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: p.planId == _plan?.planId
                        ? colors.primary1
                        : colors.textSecondary,
                  ),
                  title: Text(p.name,
                      style: TextStyle(color: colors.textPrimary)),
                  onTap: () => Navigator.pop(context, p),
                ),
              const Divider(height: 16),
              ListTile(
                leading: Icon(Icons.add, color: colors.primary1),
                title: Text(tr('title_new_schedule'),
                    style: TextStyle(color: colors.textPrimary)),
                onTap: () => Navigator.pop(context, 'new'),
              ),
              ListTile(
                leading: Icon(Icons.list_alt, color: colors.textSecondary),
                title: Text(tr('btn_manage_plans'),
                    style: TextStyle(color: colors.textPrimary)),
                onTap: () => Navigator.pop(context, 'manage'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action is WorkoutPlan) {
      await _switchTo(action);
    } else if (action == 'new') {
      await _createPlan();
    } else if (action == 'manage') {
      await _managePlans();
    }
  }

  Future<void> _openSearch() async {
    // The explorer pops a tab index when it sends the user to make a plan;
    // that tab is this one, so there is nowhere further to go.
    await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const ExerciseExplorerView()),
    );
    // "Add to today" may have changed today's list, or created the first plan.
    _onPlansChanged();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final plan = _plan;
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        automaticallyImplyLeading: false,
        toolbarHeight: 72,
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('nav_workout'),
                style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700)),
            if (plan != null)
              InkWell(
                onTap: _openPlanSheet,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(plan.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: colors.primary1,
                                fontSize: 14,
                                fontWeight: FontWeight.w600)),
                      ),
                      Icon(Icons.keyboard_arrow_down,
                          size: 20, color: colors.primary1),
                    ],
                  ),
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr('title_exercises'),
            onPressed: _openSearch,
            icon: Icon(Icons.search, color: colors.textPrimary),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final colors = context.colors;
    if (_loading) {
      return Center(child: CircularProgressIndicator(color: colors.primary1));
    }
    if (_error != null && _plans.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, color: colors.textSecondary, size: 40),
            const SizedBox(height: 10),
            Text(_error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary, fontSize: 13)),
            TextButton(onPressed: _load, child: Text(tr('btn_retry'))),
          ],
        ),
      );
    }
    final plan = _plan;
    if (plan == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.calendar_month, color: colors.primary1, size: 48),
              const SizedBox(height: 14),
              Text(tr('msg_no_schedules'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(tr('msg_no_schedules_hint'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13)),
              const SizedBox(height: 20),
              SizedBox(
                height: 48,
                width: 220,
                child: RoundButton(
                  title: tr('btn_create_plan'),
                  type: RoundButtonType.bgGradient,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  onPressed: _createPlan,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_calendarPlanId != plan.planId) {
      _calendarPlanId = plan.planId;
      _calendarKey = GlobalKey<ScheduleCalendarViewState>();
    }
    return ScheduleCalendarView(
      key: _calendarKey,
      plan: plan,
      embedded: true,
    );
  }
}
