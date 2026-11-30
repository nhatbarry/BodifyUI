import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// The catalog's JSON (exercise lists, filters, details, foods) kept on disk.
///
/// Two ways to use it:
///
/// * [get] always asks the server, but with the stored ETag. When nothing
///   changed - nearly always for a catalog - the answer is an empty 304 and
///   the stored body is used: a round trip of headers instead of the JSON.
/// * [peek] reads what is stored without the network, so a screen can draw
///   the last copy at once and let [get] replace it.
///
/// Only for responses that are the same for every user. The key is the URL;
/// tokens are not part of it.
class HttpDiskCache {
  HttpDiskCache._();

  static final HttpDiskCache instance = HttpDiskCache._();

  Directory? _dir;

  Future<Directory> _folder() async {
    final existing = _dir;
    if (existing != null) return existing;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/http-cache');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return _dir = dir;
  }

  String _name(Uri uri) =>
      sha1.convert(utf8.encode(uri.toString())).toString().substring(0, 24);

  Future<_Entry?> _read(Uri uri) async {
    try {
      final dir = await _folder();
      final meta = File('${dir.path}/${_name(uri)}.json');
      final body = File('${dir.path}/${_name(uri)}.body');
      if (!meta.existsSync() || !body.existsSync()) return null;
      final m = jsonDecode(await meta.readAsString()) as Map<String, dynamic>;
      return _Entry(
        etag: m['etag'] as String?,
        storedAt: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
        body: await body.readAsBytes(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(Uri uri, String? etag, List<int> body) async {
    try {
      final dir = await _folder();
      await File('${dir.path}/${_name(uri)}.body').writeAsBytes(body);
      await File('${dir.path}/${_name(uri)}.json').writeAsString(jsonEncode({
        'etag': etag,
        'at': DateTime.now().millisecondsSinceEpoch,
      }));
    } catch (_) {
      // A cache that cannot write is just a cache that misses.
    }
  }

  /// The stored body for [uri], if there is one younger than [maxAge].
  Future<String?> peek(Uri uri, {Duration? maxAge}) async {
    final e = await _read(uri);
    if (e == null) return null;
    if (maxAge != null && DateTime.now().difference(e.storedAt) > maxAge) {
      return null;
    }
    return utf8.decode(e.body);
  }

  /// GET [uri] through [client], revalidating the stored copy.
  Future<http.Response> get(
    http.Client client,
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    final stored = await _read(uri);
    final response = await client.get(uri, headers: {
      ...headers,
      if (stored?.etag != null) 'If-None-Match': stored!.etag!,
    });
    if (response.statusCode == 304 && stored != null) {
      // Touch the timestamp: the copy was just confirmed current.
      await _write(uri, stored.etag, stored.body);
      return http.Response.bytes(stored.body, 200, headers: {
        'content-type': 'application/json; charset=utf-8',
      });
    }
    if (response.statusCode == 200) {
      await _write(uri, response.headers['etag'], response.bodyBytes);
    }
    return response;
  }

  Future<void> clear() async {
    try {
      final dir = await _folder();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      _dir = null;
    } catch (_) {}
  }
}

class _Entry {
  final String? etag;
  final DateTime storedAt;
  final List<int> body;

  _Entry({required this.etag, required this.storedAt, required this.body});
}
