import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../logic/map_style.dart';

/// Fetches the map styles and keeps them, so that a map opens without internet
/// too. MapLibre itself keeps the map data it has already shown.
class StyleStore {
  StyleStore({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final _loaded = <bool, Map<String, Object?>>{};

  static const _refreshAfter = Duration(days: 7);

  /// The style from the last visit or from the internet. Without both a plain
  /// one, and the next map tries again.
  Future<Map<String, Object?>> load({required bool dark}) async {
    if (_loaded[dark] case final style?) return style;
    final prefs = await SharedPreferences.getInstance();
    final key = 'mapStyle.${dark ? 'dark' : 'light'}';
    final stored = _read(prefs.getString(key));
    final age = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(prefs.getInt('$key.time') ?? 0),
    );
    if (stored != null && age < _refreshAfter) return _loaded[dark] = stored;
    try {
      final response = await _client
          .get(Uri.parse(dark ? darkStyleUrl : lightStyleUrl))
          .timeout(const Duration(seconds: 8));
      final body = utf8.decode(response.bodyBytes);
      final fresh = response.statusCode == 200 ? _read(body) : null;
      if (fresh != null) {
        await prefs.setString(key, body);
        await prefs.setInt('$key.time', DateTime.now().millisecondsSinceEpoch);
        return _loaded[dark] = fresh;
      }
    } catch (_) {
      // No internet: use what is there.
    }
    return stored ?? plainStyle(dark: dark);
  }

  static Map<String, Object?>? _read(String? json) {
    if (json == null) return null;
    try {
      final style = jsonDecode(json);
      return style is Map<String, dynamic> &&
              style['layers'] is List &&
              style['sources'] is Map
          ? style
          : null;
    } on FormatException {
      return null;
    }
  }
}
