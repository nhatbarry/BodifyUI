import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/api_client.dart';
import '../core/api_config.dart';
import '../core/api_exception.dart';
import '../core/app_locale.dart';
import '../core/http_cache.dart';
import '../models/exercise_models.dart';

/// Reads the exercise catalog from the Bodify backend.
///
/// These endpoints are public - no token is attached.
class ExerciseService {
  ExerciseService._();

  static final ExerciseService instance = ExerciseService._();

  final http.Client _client = apiClient;

  /// Workout content follows the UI language: pick English and the API returns
  /// the English translations, pick Vietnamese and it returns the Vietnamese
  /// ones.
  static String get currentLanguage => LocaleController.instance.apiLanguage;

  Future<Map<String, dynamic>> _get(
      String path, Map<String, String> query) async {
    late http.Response response;
    try {
      final uri = ApiConfig.path(path).replace(queryParameters: query);
      response = await HttpDiskCache.instance
          .get(_client, uri)
          .timeout(const Duration(seconds: 120));
    } on TimeoutException {
      throw const ApiException('The server took too long to respond.');
    } catch (_) {
      throw const ApiException(
          'Cannot reach the server. Is the backend running?');
    }

    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded is Map<String, dynamic>) return decoded;
      throw const ApiException('Unexpected response from the server.');
    }
    throw ApiException(
      parseErrorMessage(decoded,
          fallback: 'Request failed (${response.statusCode})'),
      statusCode: response.statusCode,
    );
  }

  /// The last copy of a response, read from disk without the network, or
  /// null. What a screen draws while [_get] asks the server.
  Future<Map<String, dynamic>?> _peek(String path, Map<String, String> query,
      {Duration? maxAge}) async {
    final raw = await HttpDiskCache.instance.peek(
        ApiConfig.path(path).replace(queryParameters: query),
        maxAge: maxAge);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// Signed media URLs inside a stored response are reused for 24 h by the
  /// server and valid for 7 days; a copy older than this is not drawn.
  static const _peekAge = Duration(hours: 20);

  /// The stored copy of [listExercises] for the same arguments, if any.
  Future<PagedResult<ExerciseListItem>?> peekExercises({
    int page = 1,
    int limit = 20,
    String? search,
    String? muscleGroup,
    String? experienceLevel,
  }) async {
    final json = await _peek(
        '/exercises',
        _listQuery(
          page: page,
          limit: limit,
          search: search,
          muscleGroup: muscleGroup,
          experienceLevel: experienceLevel,
        ),
        maxAge: _peekAge);
    return json == null
        ? null
        : PagedResult.fromJson(json, ExerciseListItem.fromJson);
  }

  /// The stored copy of [getExercise], if any.
  Future<ExerciseDetail?> peekExercise(int exerciseId) async {
    final json = await _peek(
        '/exercises/$exerciseId', {'language': currentLanguage},
        maxAge: _peekAge);
    return json == null ? null : ExerciseDetail.fromJson(json);
  }

  Map<String, String> _listQuery({
    int page = 1,
    int limit = 20,
    String? language,
    String? search,
    String? muscleGroup,
    String? equipment,
    String? experienceLevel,
    String? exerciseType,
  }) =>
      <String, String>{
        'page': '$page',
        'limit': '$limit',
        'language': language ?? currentLanguage,
        // Only send filters that are actually set: an empty value would be
        // treated as a real filter and match nothing.
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
        if (muscleGroup != null) 'muscle_group': muscleGroup,
        if (equipment != null) 'equipment': equipment,
        if (experienceLevel != null) 'experience_level': experienceLevel,
        if (exerciseType != null) 'exercise_type': exerciseType,
      };

  /// GET /exercises
  Future<PagedResult<ExerciseListItem>> listExercises({
    int page = 1,
    int limit = 20,
    String? language,
    String? search,
    String? muscleGroup,
    String? equipment,
    String? experienceLevel,
    String? exerciseType,
  }) async {
    final query = _listQuery(
      page: page,
      limit: limit,
      language: language,
      search: search,
      muscleGroup: muscleGroup,
      equipment: equipment,
      experienceLevel: experienceLevel,
      exerciseType: exerciseType,
    );
    final json = await _get('/exercises', query);
    return PagedResult.fromJson(json, ExerciseListItem.fromJson);
  }

  /// GET /exercises/{id}
  Future<ExerciseDetail> getExercise(
    int exerciseId, {
    String? language,
  }) async {
    final json = await _get(
        '/exercises/$exerciseId', {'language': language ?? currentLanguage});
    return ExerciseDetail.fromJson(json);
  }

  /// GET /exercises/filters
  ///
  /// Returns muscle/equipment labels already translated, so the app never has
  /// to keep its own copy of those names.
  ///
  /// Kept per language for the life of the app: the catalog's muscles and
  /// equipment change with a migration, not between two openings of the
  /// exercise picker, which used to fetch them every time it opened.
  Future<ExerciseFilters> getFilters({String? language}) async {
    final lang = language ?? currentLanguage;
    final cached = _filters[lang];
    if (cached != null) return cached;
    // From disk at once when there is a copy, checked with the server behind
    // it; muscles and equipment change with a migration, not between launches.
    final stored = await _peek('/exercises/filters', {'language': lang});
    if (stored != null) {
      final filters = _filters[lang] = ExerciseFilters.fromJson(stored);
      _get('/exercises/filters', {'language': lang})
          .then((json) => _filters[lang] = ExerciseFilters.fromJson(json))
          .catchError((_) => filters);
      return filters;
    }
    final json = await _get('/exercises/filters', {'language': lang});
    return _filters[lang] = ExerciseFilters.fromJson(json);
  }

  final Map<String, ExerciseFilters> _filters = {};
}
