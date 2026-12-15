// Per-device app preferences (not secrets, not per account): Appearance, the recent servers, panels, the Linux title
// bar choice. A small JSON file next to the accounts list.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

class AppPrefs extends ChangeNotifier {
  AppPrefs([this.file]);
  final File? file;

  ThemeMode _theme = ThemeMode.system;
  double _textScale = 1.0;
  bool? _reduceMotion;
  List<String> _recent = [];
  bool _membersPanel = true;
  final Map<String, bool> _collapsed = {};

  /// System (default, as the web), dark or light.
  ThemeMode get themeMode => _theme;

  /// Appearance text size: 0.9 to 1.3, times the system's.
  double get textScale => _textScale;

  /// Null: follow the system.
  bool? get reduceMotion => _reduceMotion;

  /// Servers signed in to before, newest first (at most 5).
  List<String> get recentServers => List.unmodifiable(_recent);
  bool get membersPanel => _membersPanel;
  bool collapsed(String categoryId) => _collapsed[categoryId] ?? false;

  Future<void> load() async {
    final f = file;
    if (f == null || !await f.exists()) return;
    try {
      final j = jsonDecode(await f.readAsString()) as Map;
      _theme = ThemeMode.values.firstWhere((m) => m.name == j['theme'], orElse: () => ThemeMode.system);
      _textScale = ((j['textScale'] as num?) ?? 1.0).toDouble().clamp(0.9, 1.3);
      _reduceMotion = j['reduceMotion'] as bool?;
      _recent = [for (final r in (j['recent'] as List? ?? const [])) ?(r is String ? r : null)];
      _membersPanel = j['membersPanel'] as bool? ?? true;
      (j['collapsed'] as Map? ?? const {}).forEach((k, v) {
        if (k is String && v is bool) _collapsed[k] = v;
      });
    } catch (_) {
      // Defaults.
    }
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    final f = file;
    if (f == null) return;
    await f.parent.create(recursive: true);
    await f.writeAsString(
      jsonEncode({
        'theme': _theme.name,
        'textScale': _textScale,
        'reduceMotion': _reduceMotion,
        'recent': _recent,
        'membersPanel': _membersPanel,
        'collapsed': _collapsed,
      }),
    );
  }

  Future<void> setThemeMode(ThemeMode m) async {
    _theme = m;
    await _save();
  }

  Future<void> setTextScale(double s) async {
    _textScale = s.clamp(0.9, 1.3);
    await _save();
  }

  Future<void> setReduceMotion(bool? on) async {
    _reduceMotion = on;
    await _save();
  }

  Future<void> addRecentServer(String origin) async {
    _recent = [origin, ..._recent.where((r) => r != origin)].take(5).toList();
    await _save();
  }

  Future<void> setMembersPanel(bool on) async {
    _membersPanel = on;
    await _save();
  }

  Future<void> setCollapsed(String categoryId, bool on) async {
    _collapsed[categoryId] = on;
    await _save();
  }
}
