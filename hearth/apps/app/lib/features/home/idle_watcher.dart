// L13, automatic idle (M4 spec §2.2; the web's presence.js): on desktop, ten minutes with no pointer or key input
// sends presence:idle {idle: true}, and the next input sends {idle: false}. On phones and tablets the app going to the
// background is the signal (the socket drops soon after anyway). The server decides what others see.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class IdleWatcher {
  IdleWatcher({required this.onChange, this.timeout = const Duration(minutes: 10), this.desktop = true});

  final void Function(bool idle) onChange;
  final Duration timeout;
  final bool desktop;
  Timer? _timer;
  bool _idle = false;
  AppLifecycleListener? _life;
  bool _started = false;

  bool get idle => _idle;

  void start() {
    if (_started) return;
    _started = true;
    if (desktop) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
      HardwareKeyboard.instance.addHandler(_onKey);
      _arm();
    }
    _life = AppLifecycleListener(
      onHide: () => _set(true),
      onShow: () {
        _set(false);
        if (desktop) _arm();
      },
    );
  }

  void _onPointer(PointerEvent e) => activity();

  bool _onKey(KeyEvent e) {
    activity();
    return false;
  }

  /// Input happened: no longer idle, and the countdown starts again.
  void activity() {
    _set(false);
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer(timeout, () => _set(true));
  }

  void _set(bool v) {
    if (v == _idle) return;
    _idle = v;
    onChange(v);
  }

  void stop() {
    if (!_started) return;
    _started = false;
    _timer?.cancel();
    _life?.dispose();
    if (desktop) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
      HardwareKeyboard.instance.removeHandler(_onKey);
    }
  }
}
