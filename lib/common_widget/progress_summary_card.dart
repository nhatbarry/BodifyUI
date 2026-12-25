import 'package:flutter/material.dart';

import '../common/app_colors.dart';
import '../core/api_exception.dart';
import '../core/app_strings.dart';
import '../models/progress_models.dart';
import '../services/progress_service.dart';
import '../view/profile/progress_view.dart';

/// The last 30 days in three figures, and the way into the full progress
/// screen. That screen used to be reachable only from Settings.
class ProgressSummaryCard extends StatefulWidget {
  const ProgressSummaryCard({super.key});

  @override
  State<ProgressSummaryCard> createState() => ProgressSummaryCardState();
}

class ProgressSummaryCardState extends State<ProgressSummaryCard> {
  ProgressSummary? _summary;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final today = DateTime.now();
    try {
      final summary = await ProgressService.instance.summary(
        from: today.subtract(const Duration(days: 29)),
        to: today,
      );
      if (mounted) setState(() => _summary = summary);
    } on ApiException {
      // The figures stay dashes; the card still opens the full screen.
    }
  }

  void _open() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProgressView()),
    );
  }

  static String _volume(double kg) => kg >= 1000
      ? '${(kg / 1000).toStringAsFixed(1)} t'
      : '${kg.round()} kg';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final s = _summary;
    final figures = [
      (s == null ? '–' : '${s.sessionCount}', tr('label_sessions_short')),
      (s == null ? '–' : _volume(s.totalVolumeKg), tr('label_volume_short')),
      (
        s?.completionPercent == null
            ? '–'
            : '${s!.completionPercent!.round()}%',
        tr('label_completion_short')
      ),
    ];
    return Material(
      color: colors.primary1.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: _open,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(tr('title_progress_30d'),
                        style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700)),
                  ),
                  Text('${tr('btn_details')} ›',
                      style: TextStyle(
                          color: colors.primary1,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final f in figures)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(f.$1,
                              style: TextStyle(
                                  color: colors.textPrimary,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700)),
                          Text(f.$2,
                              style: TextStyle(
                                  color: colors.textSecondary, fontSize: 12)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
