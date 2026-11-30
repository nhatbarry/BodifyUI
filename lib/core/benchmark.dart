import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../common_widget/exercise_thumbnail.dart';
import '../services/exercise_service.dart';
import '../services/meal_service.dart';
import '../services/progress_service.dart';
import '../services/workout_plan_service.dart';
import 'api_config.dart';
import 'http_cache.dart';
import 'media_cache.dart';
import 'perf.dart';

/// One step of the benchmark: how long it took each round, and what the
/// network carried for it (Android's per-app counter, so pictures count too).
class BenchStep {
  final String name;
  final List<int> ms = [];
  final List<int> rx = [];

  BenchStep(this.name);

  int? get first => ms.isEmpty ? null : ms.first;
  int? get warmMedian => ms.length < 2 ? null : percentile(ms.sublist(1), 0.5);
  int? get firstRx => rx.isEmpty ? null : rx.first;
  int? get warmRx => rx.length < 2 ? null : percentile(rx.sublist(1), 0.5);

  Map<String, dynamic> toJson() => {
        'step': name,
        'ms': ms,
        'rx_bytes': rx,
        'first_ms': first,
        'warm_median_ms': warmMedian,
      };

  static BenchStep fromJson(Map<String, dynamic> j) => BenchStep(j['step'])
    ..ms.addAll((j['ms'] as List).cast<int>())
    ..rx.addAll((j['rx_bytes'] as List).cast<int>());
}

class BenchResult {
  final String variant;
  final String baseUrl;
  final DateTime at;
  final int rounds;
  final bool coldCache;
  final List<BenchStep> steps;
  final int? totalRx;
  final int? totalTx;
  final int totalMs;

  BenchResult({
    required this.variant,
    required this.baseUrl,
    required this.at,
    required this.rounds,
    required this.coldCache,
    required this.steps,
    required this.totalRx,
    required this.totalTx,
    required this.totalMs,
  });

  Map<String, dynamic> toJson() => {
        'variant': variant,
        'base_url': baseUrl,
        'at': at.toIso8601String(),
        'rounds': rounds,
        'cold_cache': coldCache,
        'total_ms': totalMs,
        'total_rx_bytes': totalRx,
        'total_tx_bytes': totalTx,
        'steps': [for (final s in steps) s.toJson()],
      };

  static BenchResult fromJson(Map<String, dynamic> j) => BenchResult(
        variant: j['variant'],
        baseUrl: j['base_url'],
        at: DateTime.parse(j['at']),
        rounds: j['rounds'],
        coldCache: j['cold_cache'],
        totalMs: j['total_ms'],
        totalRx: j['total_rx_bytes'],
        totalTx: j['total_tx_bytes'],
        steps: [
          for (final s in (j['steps'] as List))
            BenchStep.fromJson(s as Map<String, dynamic>)
        ],
      );
}

/// A fixed, read-only scenario through the app's own services, so whatever
/// those services do (or skip) is what gets measured. Nothing is written.
class Benchmark {
  static const _prefsKey = 'perf_last_benchmark';

  static Future<BenchResult?> last() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null) return null;
    try {
      return BenchResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<BenchResult> run(
    BuildContext context, {
    int rounds = 5,
    bool coldCache = false,
    void Function(String step, int round)? onProgress,
  }) async {
    if (coldCache) {
      await MediaCache.clear();
      await HttpDiskCache.instance.clear();
    }

    final steps = <String, BenchStep>{};
    final before = await DeviceStats.read();
    final total = Stopwatch()..start();

    Future<T> step<T>(String name, int round, Future<T> Function() body) async {
      onProgress?.call(name, round);
      final rx0 = (await DeviceStats.read()).rxBytes;
      final sw = Stopwatch()..start();
      final value = await body();
      sw.stop();
      final rx1 = (await DeviceStats.read()).rxBytes;
      final s = steps.putIfAbsent(name, () => BenchStep(name));
      s.ms.add(sw.elapsedMilliseconds);
      s.rx.add(rx0 != null && rx1 != null ? rx1 - rx0 : 0);
      return value;
    }

    final today = DateTime.now();
    for (var round = 1; round <= rounds; round++) {
      // Decoded pictures live in memory until the app closes. Dropping them
      // each round makes every round start the way a fresh launch does,
      // so what the rounds show is the disk cache (or the lack of one).
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();

      final list = await step('exercise_list', round,
          () => ExerciseService.instance.listExercises(page: 1, limit: 20));
      await step('exercise_filters', round,
          () => ExerciseService.instance.getFilters());
      if (list.items.isNotEmpty) {
        await step('exercise_detail', round,
            () => ExerciseService.instance.getExercise(list.items.first.exerciseId));
      }
      await step('images_20', round, () async {
        if (!context.mounted) return;
        await Future.wait([
          for (final item in list.items)
            if (item.listImageUrl case final url?)
              precacheImage(
                  ExerciseThumbnail.provider(url, item.listImageCacheKey),
                  context),
        ]);
      });
      await step('plan_list', round,
          () => WorkoutPlanService.instance.listPlans());
      await step('meal_day', round, () => MealService.instance.day(today));
      await step('food_search', round,
          () => MealService.instance.searchFoods(search: 'pho'));
      await step('progress_summary', round,
          () => ProgressService.instance.summary());
    }

    total.stop();
    final after = await DeviceStats.read();
    final result = BenchResult(
      variant: kBuildVariant,
      baseUrl: ApiConfig.baseUrl,
      at: DateTime.now(),
      rounds: rounds,
      coldCache: coldCache,
      steps: steps.values.toList(),
      totalMs: total.elapsedMilliseconds,
      totalRx: before.rxBytes != null && after.rxBytes != null
          ? after.rxBytes! - before.rxBytes!
          : null,
      totalTx: before.txBytes != null && after.txBytes != null
          ? after.txBytes! - before.txBytes!
          : null,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(result.toJson()));
    return result;
  }
}
