import 'package:http/http.dart' as http;

import 'perf.dart';

/// The one HTTP client every service talks to the backend through.
///
/// Each service used to own its own `http.Client`, which is its own
/// connection pool: opening Home touched four services and so made four TLS
/// handshakes to the same host, several round trips each, before a single
/// byte of data. Sharing one client keeps one warm keep-alive connection.
final http.Client apiClient = MetricsClient();
