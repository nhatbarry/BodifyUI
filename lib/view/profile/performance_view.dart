import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../common/app_colors.dart';
import '../../core/api_config.dart';
import '../../core/app_strings.dart';
import '../../core/benchmark.dart';
import '../../core/http_cache.dart';
import '../../core/media_cache.dart';
import '../../core/perf.dart';

/// Settings -> Performance: what this build costs on this phone - start-up,
/// frames, storage, traffic, every API route - and a fixed benchmark whose
/// results can be copied out and set beside the other build's.
class PerformanceView extends StatefulWidget {
  const PerformanceView({super.key});

  @override
  State<PerformanceView> createState() => _PerformanceViewState();
}

class _PerformanceViewState extends State<PerformanceView> {
  DeviceStats? _device;
  BenchResult? _bench;
  bool _running = false;
  String? _progress;
  int _rounds = 5;
  bool _coldCache = false;

  @override
  void initState() {
    super.initState();
    Perf.instance.addListener(_onPerf);
    _refreshDevice();
    Benchmark.last().then((r) {
      if (mounted && r != null) setState(() => _bench ??= r);
    });
  }

  @override
  void dispose() {
    Perf.instance.removeListener(_onPerf);
    super.dispose();
  }

  void _onPerf() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshDevice() async {
    final d = await DeviceStats.read();
    if (mounted) setState(() => _device = d);
  }

  Future<void> _runBenchmark() async {
    setState(() {
      _running = true;
      _progress = null;
    });
    try {
      final r = await Benchmark.run(
        context,
        rounds: _rounds,
        coldCache: _coldCache,
        onProgress: (step, round) {
          if (mounted) {
            setState(() => _progress = '$round/$_rounds · ${_label(step)}');
          }
        },
      );
      if (mounted) setState(() => _bench = r);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _progress = null;
        });
      }
      _refreshDevice();
    }
  }

  Future<void> _copy() async {
    final p = Perf.instance;
    final data = {
      'variant': kBuildVariant,
      'base_url': ApiConfig.baseUrl,
      'at': DateTime.now().toIso8601String(),
      'since': p.since.toIso8601String(),
      'first_frame_ms': p.firstFrameMs,
      'home_ready_ms': p.homeReadyMs,
      'frames': {
        'count': p.frames,
        'janky': p.jankyFrames,
        'worst_ms': p.worstFrameMs,
        'avg_build_ms': p.avgBuildMs,
        'avg_raster_ms': p.avgRasterMs,
      },
      'device': _device?.toJson(),
      'timings': {
        for (final e in p.timings.entries)
          e.key: {
            'count': e.value.length,
            'median_ms': percentile(e.value, 0.5),
            'p95_ms': percentile(e.value, 0.95),
            'ms': e.value,
          }
      },
      'endpoints': [for (final e in p.endpoints.values) e.toJson()],
      'benchmark': _bench?.toJson(),
    };
    await Clipboard.setData(
        ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('toast_perf_copied'))));
    }
  }

  Future<void> _clearCache() async {
    await MediaCache.clear();
    await HttpDiskCache.instance.clear();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await _refreshDevice();
  }

  String _label(String key) {
    final s = tr('perf_$key');
    return s == 'perf_$key' ? key : s;
  }

  // ---- drawing ----

  Widget _section(String title, List<Widget> children, {Widget? action}) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(15, 12, 15, 12),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(15),
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 2)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ),
              if (action != null) action,
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(color: c.textSecondary, fontSize: 13)),
          ),
          Text(value,
              style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }

  /// A small table: first column left, the rest right-aligned numbers.
  Widget _table(List<String> header, List<List<String>> rows,
      {List<int> flex = const []}) {
    final c = context.colors;
    int f(int i) => i < flex.length ? flex[i] : (i == 0 ? 4 : 2);
    Widget line(List<String> cells, {bool head = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < cells.length; i++)
                Expanded(
                  flex: f(i),
                  child: Text(
                    cells[i],
                    textAlign: i == 0 ? TextAlign.left : TextAlign.right,
                    style: TextStyle(
                      color: head ? c.textSecondary : c.textPrimary,
                      fontSize: head ? 11 : 12,
                      fontWeight: head ? FontWeight.w500 : FontWeight.w400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
        );
    return Column(
      children: [
        line(header, head: true),
        Divider(height: 1, color: c.surfaceVariant),
        for (final r in rows) line(r),
      ],
    );
  }

  String _ms(num? v) => v == null || v < 0 ? '-' : '${v.round()} ms';

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final p = Perf.instance;
    final d = _device;

    final endpoints = p.endpoints.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    final timings = p.timings.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    return Scaffold(
      backgroundColor: c.surface,
      appBar: AppBar(
        backgroundColor: c.surface,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: c.textPrimary),
        title: Text(tr('title_performance'),
            style: TextStyle(
                color: c.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            tooltip: tr('btn_perf_copy'),
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: _copy,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refreshDevice,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
          children: [
            _section(tr('title_perf_build'), [
              _row(tr('label_perf_variant'), kBuildVariant),
              _row(tr('label_perf_server'),
                  Uri.parse(ApiConfig.baseUrl).host),
            ]),
            _section(tr('title_perf_benchmark'), [
              Row(
                children: [
                  Text(tr('label_perf_rounds'),
                      style: TextStyle(color: c.textSecondary, fontSize: 13)),
                  const Spacer(),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                        visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: 3, label: Text('3')),
                      ButtonSegment(value: 5, label: Text('5')),
                      ButtonSegment(value: 10, label: Text('10')),
                    ],
                    selected: {_rounds},
                    onSelectionChanged: _running
                        ? null
                        : (s) => setState(() => _rounds = s.first),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(tr('label_perf_cold_cache'),
                    style: TextStyle(color: c.textSecondary, fontSize: 13)),
                value: _coldCache,
                activeThumbColor: c.primary1,
                onChanged:
                    _running ? null : (v) => setState(() => _coldCache = v),
              ),
              const SizedBox(height: 4),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.primary1),
                onPressed: _running ? null : _runBenchmark,
                child: _running
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white)),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(_progress ?? '',
                                overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      )
                    : Text(tr('btn_perf_run')),
              ),
              if (_bench case final b?) ...[
                const SizedBox(height: 12),
                _row(tr('label_perf_total_time'), _ms(b.totalMs)),
                _row(tr('label_perf_total_rx'), formatBytes(b.totalRx)),
                _row(tr('label_perf_total_tx'), formatBytes(b.totalTx)),
                _row(tr('label_perf_run_info'),
                    '${b.variant} · ${b.rounds}×${b.coldCache ? ' · ${tr('label_perf_cold')}' : ''}'),
                const SizedBox(height: 8),
                _table(
                  [
                    '',
                    tr('label_perf_first'),
                    tr('label_perf_warm'),
                    tr('label_perf_first_rx'),
                    tr('label_perf_warm_rx'),
                  ],
                  [
                    for (final s in b.steps)
                      [
                        _label(s.name),
                        _ms(s.first),
                        _ms(s.warmMedian),
                        formatBytes(s.firstRx),
                        formatBytes(s.warmRx),
                      ]
                  ],
                  flex: const [4, 2, 2, 3, 3],
                ),
              ],
            ]),
            _section(tr('title_perf_startup'), [
              _row(tr('label_perf_first_frame'), _ms(p.firstFrameMs)),
              _row(tr('label_perf_home_ready'), _ms(p.homeReadyMs)),
            ]),
            _section(
              tr('title_perf_storage'),
              [
                _row(tr('label_perf_apk'), formatBytes(d?.apkBytes)),
                _row(tr('label_perf_app'), formatBytes(d?.appBytes)),
                _row(tr('label_perf_data'), formatBytes(d?.dataBytes)),
                _row(tr('label_perf_cache'), formatBytes(d?.cacheBytes)),
                _row(tr('label_perf_image_cache'),
                    '${formatBytes(d?.imageCacheBytes)} · ${d?.imageCacheFiles ?? '-'}'),
                _row(tr('label_perf_video_cache'),
                    '${formatBytes(d?.videoCacheBytes)} · ${d?.videoCacheFiles ?? '-'}'),
                _row(tr('label_perf_ram'),
                    '${formatBytes(d?.rssBytes)} / ${formatBytes(d?.maxRssBytes)}'),
              ],
              action: TextButton(
                onPressed: _clearCache,
                child: Text(tr('btn_perf_clear_cache'),
                    style: TextStyle(color: c.primary1, fontSize: 12)),
              ),
            ),
            _section(tr('title_perf_network'), [
              _row(tr('label_perf_rx_boot'), formatBytes(d?.rxBytes)),
              _row(tr('label_perf_tx_boot'), formatBytes(d?.txBytes)),
              _row(tr('label_perf_requests'), '${p.totalRequests}'),
              _row(tr('label_perf_bytes_in'), formatBytes(p.totalBytesIn)),
              _row(tr('label_perf_bytes_out'), formatBytes(p.totalBytesOut)),
            ]),
            _section(tr('title_perf_frames'), [
              _row(tr('label_perf_frames'), '${p.frames}'),
              _row(
                  tr('label_perf_janky'),
                  p.frames == 0
                      ? '-'
                      : '${p.jankyFrames} · ${(p.jankyFrames * 100 / p.frames).toStringAsFixed(1)}%'),
              _row(tr('label_perf_worst_frame'), _ms(p.worstFrameMs)),
              _row(tr('label_perf_avg_build'),
                  '${p.avgBuildMs.toStringAsFixed(1)} ms'),
              _row(tr('label_perf_avg_raster'),
                  '${p.avgRasterMs.toStringAsFixed(1)} ms'),
            ]),
            _section(tr('title_perf_screens'), [
              if (timings.isEmpty)
                Text('-', style: TextStyle(color: c.textSecondary))
              else
                _table(
                  ['', 'n', 'median', 'p95'],
                  [
                    for (final e in timings)
                      [
                        _label(e.key),
                        '${e.value.length}',
                        _ms(percentile(e.value, 0.5)),
                        _ms(percentile(e.value, 0.95)),
                      ]
                  ],
                ),
            ]),
            _section(
              tr('title_perf_api'),
              [
                if (endpoints.isEmpty)
                  Text('-', style: TextStyle(color: c.textSecondary))
                else
                  _table(
                    ['', 'n', 'median', 'server', 'db', 'SQL', 'KB'],
                    [
                      for (final e in endpoints)
                        [
                          e.key,
                          '${e.count}',
                          _ms(e.median),
                          e.serverMs.isEmpty ? '-' : _ms(e.serverMedian),
                          e.dbMs.isEmpty ? '-' : _ms(e.dbMedian),
                          e.sql.isEmpty ? '-' : e.sqlAvg.toStringAsFixed(1),
                          (e.bytesIn / e.count / 1024).toStringAsFixed(1),
                        ]
                    ],
                    flex: const [6, 1, 3, 3, 2, 2, 2],
                  ),
              ],
              action: TextButton(
                onPressed: p.reset,
                child: Text(tr('btn_perf_reset'),
                    style: TextStyle(color: c.primary1, fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
