// One session's place in the app (M4 spec §3.5): the base location plus the overlays on top. The base location is
// kept in the database (Meta 'nav.last') so the app opens where it was ("restore last place").
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/store/database.dart';
import '../contracts/nav.dart';

class NavController implements Nav {
  NavController({this.db});
  final CindrlyDatabase? db;

  final _location = ValueNotifier<NavLocation>(const HomeLocation());
  final _overlays = ValueNotifier<List<OverlayLocation>>(const []);
  final _history = <NavLocation>[];
  final _backHandlers = <bool Function()>[];
  Timer? _save;

  @override
  ValueListenable<NavLocation> get location => _location;
  @override
  ValueListenable<List<OverlayLocation>> get overlays => _overlays;

  /// Restores the last place, if one was kept.
  Future<void> restore() async {
    final raw = await db?.getMeta('nav.last');
    if (raw == null) return;
    try {
      final l = NavLocation.fromJson(jsonDecode(raw));
      if (l != null) _location.value = l;
    } catch (_) {}
  }

  @override
  void go(NavLocation l) {
    if (l is OverlayLocation) return openOverlay(l);
    if (l == _location.value) return;
    _history.add(_location.value);
    if (_history.length > 50) _history.removeAt(0);
    _location.value = l;
    _overlays.value = const [];
    if (l is! MessageLocation) {
      _save?.cancel();
      _save = Timer(const Duration(milliseconds: 300), () {
        unawaited(db?.setMeta('nav.last', jsonEncode(l.toJson())));
      });
    }
  }

  @override
  void replace(NavLocation l) {
    if (l is OverlayLocation) return openOverlay(l);
    if (l == _location.value) return;
    if (_history.isNotEmpty && _history.last == l) _history.removeLast();
    _location.value = l;
    _overlays.value = const [];
    if (l is! MessageLocation) {
      _save?.cancel();
      _save = Timer(const Duration(milliseconds: 300), () {
        unawaited(db?.setMeta('nav.last', jsonEncode(l.toJson())));
      });
    }
  }

  @override
  void openOverlay(OverlayLocation l) {
    if (_overlays.value.isNotEmpty && _overlays.value.last == l) return;
    _overlays.value = [..._overlays.value, l];
  }

  @override
  void closeOverlay(OverlayLocation l) {
    _overlays.value = [
      for (final o in _overlays.value)
        if (o != l) o,
    ];
  }

  @override
  VoidCallback addBackHandler(bool Function() handler) {
    _backHandlers.add(handler);
    return () => _backHandlers.remove(handler);
  }

  @override
  void back() {
    for (final h in _backHandlers.reversed.toList()) {
      if (h()) return;
    }
    if (_overlays.value.isNotEmpty) {
      _overlays.value = _overlays.value.sublist(0, _overlays.value.length - 1);
      return;
    }
    if (_history.isNotEmpty) {
      _location.value = _history.removeLast();
      return;
    }
    // Up one level: a conversation goes back to its list.
    final l = _location.value;
    if (l is ChannelLocation) {
      _location.value = ServerHomeLocation(l.serverId);
    } else if (l is DmLocation || l is GroupLocation) {
      _location.value = const HomeLocation();
    }
  }

  /// True when [back] would do something (phones: the system back gesture is ours).
  bool get canGoBack => _overlays.value.isNotEmpty || _history.isNotEmpty || _location.value is! HomeLocation;

  void dispose() {
    _save?.cancel();
    _location.dispose();
    _overlays.dispose();
  }
}
