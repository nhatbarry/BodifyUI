import 'package:flutter/material.dart';

import '../common/app_colors.dart';
import '../core/api_exception.dart';
import '../core/app_strings.dart';
import '../models/meal_models.dart';
import '../services/meal_service.dart';

/// Home's second card: today's kcal against the target, and the two ways in.
///
/// Only eaten food counts toward the ring, the same rule as the diary and
/// `/nutrition/summary`. Planned food that has not been ticked yet is the
/// orange line underneath.
class TodayNutritionCard extends StatefulWidget {
  final VoidCallback onOpenDiary;
  final VoidCallback onAddFood;
  final VoidCallback onPhoto;

  const TodayNutritionCard({
    super.key,
    required this.onOpenDiary,
    required this.onAddFood,
    required this.onPhoto,
  });

  @override
  State<TodayNutritionCard> createState() => TodayNutritionCardState();
}

class TodayNutritionCardState extends State<TodayNutritionCard> {
  static const _eatenColor = Color(0xFF2FA866);
  static const _plannedColor = Color(0xFFD9822B);

  DayDiary? _diary;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    try {
      final diary = await MealService.instance.day(DateTime.now());
      if (mounted) {
        setState(() {
          _diary = diary;
          _error = false;
        });
      }
    } on ApiException {
      if (mounted && _diary == null) setState(() => _error = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('title_today_nutrition').toUpperCase(),
                  style: const TextStyle(
                    color: _eatenColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              TextButton(
                onPressed: widget.onOpenDiary,
                child: Text('${tr('btn_open_diary')} ›',
                    style: TextStyle(
                        color: colors.primary1,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          if (_error)
            Row(
              children: [
                Expanded(
                  child: Text(tr('msg_today_load_failed'),
                      style:
                          TextStyle(color: colors.textSecondary, fontSize: 14)),
                ),
                TextButton(onPressed: reload, child: Text(tr('btn_retry'))),
              ],
            )
          else
            _summary(),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _action(Icons.add, tr('btn_log_food'), widget.onAddFood),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _action(Icons.photo_camera_outlined, tr('btn_take_photo'),
                    widget.onPhoto),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summary() {
    final colors = context.colors;
    final diary = _diary;
    final eaten = diary?.totals.energyKcal ?? 0;
    final target = diary?.target?.energyKcal;
    final plannedLeft = [
      for (final m in diary?.meals ?? const <Meal>[])
        for (final i in m.items)
          if (i.isPlanned) i.energyKcal,
    ].fold<double>(0, (a, b) => a + b);

    final String headline;
    if (target == null || target <= 0) {
      headline = tr('msg_no_target_set');
    } else if (eaten <= target) {
      headline = tr('label_kcal_remaining')
          .replaceFirst('{n}', '${(target - eaten).round()}');
    } else {
      headline =
          tr('label_kcal_over').replaceFirst('{n}', '${(eaten - target).round()}');
    }

    final totals = diary?.totals;
    final g = tr('unit_gram');
    final macros = totals == null
        ? ''
        : '${tr('label_protein')} ${totals.proteinG.round()}$g · '
            '${tr('label_carb')} ${totals.carbG.round()}$g · '
            '${tr('label_fat')} ${totals.fatG.round()}$g';

    return Row(
      children: [
        SizedBox(
          width: 84,
          height: 84,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: diary == null
                      ? null
                      : target == null || target <= 0
                          ? 0
                          : (eaten / target).clamp(0.0, 1.0),
                  strokeWidth: 8,
                  strokeCap: StrokeCap.round,
                  color: _eatenColor,
                  backgroundColor: colors.textSecondary.withValues(alpha: 0.15),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${eaten.round()}',
                      style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700)),
                  Text(
                      target == null || target <= 0
                          ? tr('unit_kcal')
                          : '/ ${target.round()}',
                      style: TextStyle(
                          color: colors.textSecondary, fontSize: 10.5)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(headline,
                  style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700)),
              if (macros.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(macros,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12.5)),
              ],
              if (plannedLeft > 0) ...[
                const SizedBox(height: 4),
                Text(
                  tr('label_planned_more')
                      .replaceFirst('{n}', '${plannedLeft.round()}'),
                  style: const TextStyle(color: _plannedColor, fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) {
    final colors = context.colors;
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 19, color: colors.textPrimary),
      label: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              color: colors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600)),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 46),
        backgroundColor: colors.surface,
        side: BorderSide(color: colors.textSecondary.withValues(alpha: 0.25)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(23)),
      ),
    );
  }
}
