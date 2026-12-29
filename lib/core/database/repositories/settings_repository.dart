import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../models/reader_theme_preset.dart';

class SettingsRepository {
  SettingsRepository(this._db);

  final Database _db;

  Future<String?> getString(String key) async {
    final rows = await _db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setString(String key, String value) async {
    await _db.insert(
      'app_settings',
      {
        'key': key,
        'value': value,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int?> getInt(String key) async {
    final raw = await getString(key);
    return raw == null ? null : int.tryParse(raw);
  }

  Future<void> setInt(String key, int value) => setString(key, value.toString());

  Future<double?> getDouble(String key) async {
    final raw = await getString(key);
    return raw == null ? null : double.tryParse(raw);
  }

  Future<void> setDouble(String key, double value) =>
      setString(key, value.toString());

  Future<bool?> getBool(String key) async {
    final raw = await getString(key);
    if (raw == null) return null;
    return raw == 'true';
  }

  Future<void> setBool(String key, bool value) =>
      setString(key, value ? 'true' : 'false');

  Future<Map<String, Object?>?> getJsonMap(String key) async {
    final raw = await getString(key);
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, Object?>) return decoded;
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
    return null;
  }

  Future<void> setJsonMap(String key, Map<String, Object?> value) =>
      setString(key, jsonEncode(value));

  Future<void> remove(String key) async {
    await _db.delete('app_settings', where: 'key = ?', whereArgs: [key]);
  }

  Future<Map<String, String>> getAllSettings() async {
    final rows = await _db.query('app_settings');
    return {
      for (final row in rows) row['key']! as String: row['value']! as String,
    };
  }

  Future<List<ReaderThemePreset>> getReaderThemes() async {
    final rows = await _db.query(
      'reader_themes',
      orderBy: 'is_built_in DESC, LOWER(name) ASC',
    );
    return rows.map(ReaderThemePreset.fromMap).toList();
  }

  Future<ReaderThemePreset?> getReaderThemeById(String id) async {
    final rows = await _db.query(
      'reader_themes',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ReaderThemePreset.fromMap(rows.first);
  }

  Future<void> upsertReaderTheme(ReaderThemePreset preset) async {
    await _db.insert(
      'reader_themes',
      preset.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteReaderTheme(String id) async {
    await _db.delete(
      'reader_themes',
      where: 'id = ? AND is_built_in = 0',
      whereArgs: [id],
    );
  }
}
