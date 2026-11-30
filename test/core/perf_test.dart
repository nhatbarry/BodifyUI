import 'package:bodify/core/perf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('ids, uuids and dates collapse into one route', () {
    expect(routeOf(Uri.parse('https://x/api/v1/exercises/42')),
        '/exercises/{id}');
    expect(
        routeOf(Uri.parse(
            'https://x/api/v1/workout-plans/7/dates/2026-11-30/exercises')),
        '/workout-plans/{id}/dates/{date}/exercises');
    expect(
        routeOf(Uri.parse(
            'https://x/api/v1/admin/users/0f3022f3-1111-2222-3333-444455556666')),
        '/admin/users/{id}');
    expect(routeOf(Uri.parse('https://r2/abs/push-up/thumb_icon.webp?X-Amz=1')),
        'media .webp');
  });

  test('the client records time, bytes and the server timing', () async {
    Perf.instance.reset();
    final client = MetricsClient(MockClient((req) async => http.Response(
          '{"ok":true}',
          200,
          headers: {'server-timing': 'app;dur=12.5, db;dur=4.0;desc="3"'},
        )));
    final r = await client.post(Uri.parse('https://x/api/v1/meals'),
        body: 'abcd');
    expect(r.body, '{"ok":true}');

    final s = Perf.instance.endpoints['POST /meals']!;
    expect(s.count, 1);
    expect(s.bytesIn, 11);
    expect(s.bytesOut, 4);
    expect(s.serverMedian, 12.5);
    expect(s.dbMedian, 4.0);
    expect(s.sql, [3]);
  });
}
