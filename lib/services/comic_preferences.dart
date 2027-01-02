import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// One versioned snapshot per title. Disabling a snapshot keeps it available
/// for the next opt-in without modifying the shared comic defaults.
class ComicPreferences {
  ComicPreferences(this._store, String bookId)
    : _key = 'comic_reader_profile.v1.$bookId' {
    final raw = _store.get(_key);
    if (raw is! String) return;
    try {
      final data = jsonDecode(raw);
      if (data is Map<String, dynamic> &&
          data['values'] is Map<String, dynamic>) {
        _values = Map.of(data['values'] as Map<String, dynamic>);
        enabled = data['enabled'] == true;
      }
    } on FormatException {
      // A damaged per-title entry must not hide the global reading mode.
    }
  }

  final SharedPreferences _store;
  final String _key;
  Map<String, dynamic>? _values;
  bool enabled = false;
  Object? get(String key) =>
      enabled ? (_values?[key] ?? _store.get(key)) : _store.get(key);

  Future<bool> toggle(bool value, Map<String, Object> current) {
    _values ??= Map.of(current);
    enabled = value;
    return _save();
  }

  Future<bool> write(String key, Object value) {
    if (enabled) {
      _values![key] = value;
      return _save();
    }
    return switch (value) {
      bool v => _store.setBool(key, v),
      int v => _store.setInt(key, v),
      _ => _store.setString(key, value as String),
    };
  }

  Future<bool> _save() => _store.setString(
    _key,
    jsonEncode({'enabled': enabled, 'values': _values}),
  );
}
