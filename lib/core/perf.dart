import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Which build this is. The baseline copy (no caching, no compression, no
/// optimistic drawing) sets this to `baseline`, so exported results say
/// which app produced them.
const String kBuildVariant =
    String.fromEnvironment('BODIFY_VARIANT', defaultValue: 'optimized');

/// Aggregated figures for one API route, e.g. `GET /exercises/{id}`.
class EndpointStats {
  final String key;
  final List<int> ms = [];
  final List<double> serverMs = [];
  final List<double> dbMs = [];
  final List<int> sql = [];
  int bytesIn = 0;
  int bytesOut = 0;
  int errors = 0;

  EndpointStats(this.key);

  int get count => ms.length;
  int get median => percentile(ms, 0.5);
  int get p95 => percentile(ms, 0.95);
  double get serverMedian => medianOf(serverMs);
  double get dbMedian => medianOf(dbMs);
  double get sqlAvg =>
      sql.isEmpty ? 0 : sql.reduce((a, b) => a + b) / sql.length;

  Map<String, dynamic> toJson() => {
        'route': key,
        'count': count,
        'median_ms': median,
        'p95_ms': p95,
        'server_median_ms': serverMs.isEmpty ? null : serverMedian,
        'db_median_ms': dbMs.isEmpty ? null : dbMedian,
        'sql_avg': sql.isEmpty ? null : sqlAvg,
        'bytes_in': bytesIn,
        'bytes_out': bytesOut,
        'errors': errors,
      };
}

int percentile(List<int> values, double p) {
  if (values.isEmpty) return 0;
  final s = [...values]..sort();
  return s[((s.length - 1) * p).round()];
}

double medianOf(List<double> values) {
  if (values.isEmpty) return 0;
  final s = [...values]..sort();
  return s[((s.length - 1) * 0.5).round()];
}

/// One in-flight screen or action timing. [done] records once, after the
/// frame that shows the result has been drawn.
class PerfTimer {
  final String name;
  final Stopwatch _sw = Stopwatch()..start();
  bool _finished = false;

  PerfTimer._(this.name);

  void done() {
    if (_finished) return;
    _finished = true;
    SchedulerBinding.instance.scheduleFrame();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _sw.stop();
      Perf.instance._recordTiming(name, _sw.elapsedMilliseconds);
    });
  }

  /// Gives up without recording (the load failed, or the screen left).
  void cancel() => _finished = true;
}

/// Everything the performance screen shows that is measured inside the app.
/// Memory only: a restart starts a new measuring session, which is what a
/// cold-start comparison wants anyway.
class Perf extends ChangeNotifier {
  Perf._();

  static final Perf instance = Perf._();

  static const MethodChannel _channel = MethodChannel('bodify/perf');

  final Map<String, EndpointStats> endpoints = {};
  final Map<String, List<int>> timings = {};
  DateTime since = DateTime.now();

  int? firstFrameMs;
  int? homeReadyMs;

  int frames = 0;
  int jankyFrames = 0;
  int worstFrameMs = 0;
  int _buildMicros = 0;
  int _rasterMicros = 0;

  double get avgBuildMs => frames == 0 ? 0 : _buildMicros / frames / 1000;
  double get avgRasterMs => frames == 0 ? 0 : _rasterMicros / frames / 1000;

  bool _started = false;
  Timer? _notifyTimer;

  /// Hooks frame timings and records how long the first frame took after the
  /// process started. Called once from `main`.
  void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      firstFrameMs ??= await sinceProcessStart();
      _changed();
    });
  }

  /// Milliseconds since Android started this process, or null elsewhere.
  Future<int?> sinceProcessStart() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('uptime');
      return (r?['since_start_ms'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  /// The main tabs drew for the first time in this process.
  Future<void> markHomeReady() async {
    if (homeReadyMs != null) return;
    homeReadyMs = -1;
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      homeReadyMs = await sinceProcessStart();
      _changed();
    });
  }

  void _onTimings(List<FrameTiming> list) {
    for (final t in list) {
      frames++;
      final total = t.totalSpan.inMilliseconds;
      if (total > worstFrameMs) worstFrameMs = total;
      // A 60 Hz frame budget. Build and raster run in parallel on different
      // threads, so the frame missed it if either one alone went over.
      if (t.buildDuration.inMicroseconds > 16667 ||
          t.rasterDuration.inMicroseconds > 16667) {
        jankyFrames++;
      }
      _buildMicros += t.buildDuration.inMicroseconds;
      _rasterMicros += t.rasterDuration.inMicroseconds;
    }
    _changed();
  }

  PerfTimer timer(String name) => PerfTimer._(name);

  void _recordTiming(String name, int ms) {
    timings.putIfAbsent(name, () => []).add(ms);
    _changed();
  }

  void recordRequest({
    required String method,
    required Uri url,
    required int ms,
    required int status,
    required int bytesIn,
    required int bytesOut,
    String? serverTiming,
  }) {
    final key = '$method ${_routeOf(url)}';
    final s = endpoints.putIfAbsent(key, () => EndpointStats(key));
    s.ms.add(ms);
    s.bytesIn += bytesIn;
    s.bytesOut += bytesOut;
    if (status >= 400) s.errors++;
    if (serverTiming != null) _parseServerTiming(serverTiming, s);
    _changed();
  }

  void reset() {
    endpoints.clear();
    timings.clear();
    frames = 0;
    jankyFrames = 0;
    worstFrameMs = 0;
    _buildMicros = 0;
    _rasterMicros = 0;
    since = DateTime.now();
    notifyListeners();
  }

  int get totalRequests =>
      endpoints.values.fold(0, (sum, e) => sum + e.count);
  int get totalBytesIn =>
      endpoints.values.fold(0, (sum, e) => sum + e.bytesIn);
  int get totalBytesOut =>
      endpoints.values.fold(0, (sum, e) => sum + e.bytesOut);

  /// Coalesces bursts (a frame callback per frame) into one rebuild of the
  /// performance screen every half second.
  void _changed() {
    if (!hasListeners || _notifyTimer != null) return;
    _notifyTimer = Timer(const Duration(milliseconds: 500), () {
      _notifyTimer = null;
      notifyListeners();
    });
  }

  static final _uuid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  static final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _int = RegExp(r'^\d+$');

  static String _routeOf(Uri url) {
    var path = url.path;
    final i = path.indexOf('/api/v1');
    if (i < 0) {
      // Catalog pictures and clips: one row per file type, not per file.
      final dot = path.lastIndexOf('.');
      return 'media ${dot >= 0 ? path.substring(dot) : ''}';
    }
    path = path.substring(i + 7);
    return path
        .split('/')
        .map((seg) => _int.hasMatch(seg) || _uuid.hasMatch(seg)
            ? '{id}'
            : _date.hasMatch(seg)
                ? '{date}'
                : seg)
        .join('/');
  }

  static final _metric = RegExp(r'(\w+);dur=([\d.]+)(?:;desc="(\d+)")?');

  static void _parseServerTiming(String header, EndpointStats s) {
    for (final m in _metric.allMatches(header)) {
      final dur = double.tryParse(m.group(2)!) ?? 0;
      if (m.group(1) == 'app') s.serverMs.add(dur);
      if (m.group(1) == 'db') {
        s.dbMs.add(dur);
        final n = int.tryParse(m.group(3) ?? '');
        if (n != null) s.sql.add(n);
      }
    }
  }
}

/// The http.Client every service uses: times each request to the end of its
/// body, counts bytes both ways and reads the server's Server-Timing.
class MetricsClient extends http.BaseClient {
  final http.Client _inner;

  MetricsClient([http.Client? inner]) : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final sw = Stopwatch()..start();
    final bytesOut = request.contentLength ?? 0;
    final response = await _inner.send(request);
    var bytesIn = 0;
    var recorded = false;
    void record() {
      if (recorded) return;
      recorded = true;
      sw.stop();
      Perf.instance.recordRequest(
        method: request.method,
        url: request.url,
        ms: sw.elapsedMilliseconds,
        status: response.statusCode,
        bytesIn: bytesIn,
        bytesOut: bytesOut,
        serverTiming: response.headers['server-timing'],
      );
    }

    final counted = response.stream.transform(
      StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, sink) {
          bytesIn += chunk.length;
          sink.add(chunk);
        },
        handleDone: (sink) {
          record();
          sink.close();
        },
        handleError: (e, st, sink) {
          record();
          sink.addError(e, st);
        },
      ),
    );

    return http.StreamedResponse(
      counted,
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}

/// Storage, traffic and memory as Android reports them for this app.
class DeviceStats {
  final int? apkBytes;
  final int? appBytes;
  final int? dataBytes;
  final int? cacheBytes;
  final int? imageCacheBytes;
  final int? imageCacheFiles;
  final int? videoCacheBytes;
  final int? videoCacheFiles;
  final int? rxBytes;
  final int? txBytes;
  final int rssBytes;
  final int maxRssBytes;

  const DeviceStats({
    this.apkBytes,
    this.appBytes,
    this.dataBytes,
    this.cacheBytes,
    this.imageCacheBytes,
    this.imageCacheFiles,
    this.videoCacheBytes,
    this.videoCacheFiles,
    this.rxBytes,
    this.txBytes,
    required this.rssBytes,
    required this.maxRssBytes,
  });

  static Future<DeviceStats> read() async {
    Map<String, dynamic>? r;
    try {
      r = await Perf._channel.invokeMapMethod<String, dynamic>('stats');
    } catch (_) {
      r = null;
    }
    int? n(String k) => (r?[k] as num?)?.toInt();
    return DeviceStats(
      apkBytes: n('apk_bytes'),
      appBytes: n('app_bytes'),
      dataBytes: n('data_bytes'),
      cacheBytes: n('cache_bytes'),
      imageCacheBytes: n('image_cache_bytes'),
      imageCacheFiles: n('image_cache_files'),
      videoCacheBytes: n('video_cache_bytes'),
      videoCacheFiles: n('video_cache_files'),
      rxBytes: n('rx_bytes'),
      txBytes: n('tx_bytes'),
      rssBytes: ProcessInfo.currentRss,
      maxRssBytes: ProcessInfo.maxRss,
    );
  }

  Map<String, dynamic> toJson() => {
        'apk_bytes': apkBytes,
        'app_bytes': appBytes,
        'data_bytes': dataBytes,
        'cache_bytes': cacheBytes,
        'image_cache_bytes': imageCacheBytes,
        'image_cache_files': imageCacheFiles,
        'video_cache_bytes': videoCacheBytes,
        'video_cache_files': videoCacheFiles,
        'rx_bytes': rxBytes,
        'tx_bytes': txBytes,
        'rss_bytes': rssBytes,
        'max_rss_bytes': maxRssBytes,
      };
}

String formatBytes(int? b) {
  if (b == null) return '-';
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1024 * 1024 * 1024) {
    return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

@visibleForTesting
String routeOf(Uri url) => Perf._routeOf(url);
