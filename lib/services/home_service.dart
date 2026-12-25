import 'dart:async';
import 'dart:convert';

import '../core/api_client.dart';
import '../core/api_config.dart';
import 'auth_service.dart';

/// `GET /home`: the four reads the home screen makes, in one request.
///
/// The widgets on Home still call their own services, so nothing about who
/// owns what changed. [prime] starts the one request before they build; each
/// service asks [take] for its part first and only goes to its own route when
/// there is none (another screen, a refresh later on, or a backend without
/// `/home`). A part is handed out once, so the next reload is a real one.
class HomeService {
  HomeService._();

  static final HomeService instance = HomeService._();

  /// The widest activity grid the card draws: 26 weeks.
  static const activityDays = 182;

  Future<Map<String, dynamic>?>? _pending;
  final Set<String> _taken = {};
  DateTime? _primedAt;
  DateTime? historyFrom;
  DateTime? historyTo;

  /// Starts the request. Called by Home before its widgets build.
  void prime({required DateTime historyFrom, required DateTime historyTo}) {
    this.historyFrom = _day(historyFrom);
    this.historyTo = _day(historyTo);
    _taken.clear();
    _primedAt = DateTime.now();
    _pending = _fetch();
  }

  Future<Map<String, dynamic>?> _fetch() async {
    try {
      final token = await AuthService.instance.validAccessToken();
      if (token == null) return null;
      final response = await apiClient.get(
        ApiConfig.path('/home').replace(queryParameters: {
          'activity_days': '$activityDays',
          'history_from': _iso(historyFrom!),
          'history_to': _iso(historyTo!),
        }),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 120));
      if (response.statusCode != 200) return null;
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// The part named [key] of the primed answer: `(true, value)` the first
  /// time it is asked for (value may be null - "no weigh-in yet" is an
  /// answer), `(false, null)` when there is nothing primed to hand out.
  Future<(bool, dynamic)> take(String key) async {
    final pending = _pending;
    final at = _primedAt;
    if (pending == null ||
        at == null ||
        DateTime.now().difference(at) > const Duration(seconds: 15) ||
        _taken.contains(key)) {
      return (false, null);
    }
    _taken.add(key);
    final body = await pending;
    if (body == null || !body.containsKey(key)) return (false, null);
    return (true, body[key]);
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
