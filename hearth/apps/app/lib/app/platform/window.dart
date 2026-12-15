// The window on Windows and Linux (M4 spec §3.2): our own title bar, no plugin. The runners answer one method channel,
// `cindrly/window`: minimize, toggleMaximize, close, startDrag, systemTitleBar (Linux: whether the system's own
// title bar is on), and push state events (focused, maximized, fullscreen) back as `state` calls.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class WindowState {
  const WindowState({this.focused = true, this.maximized = false, this.fullscreen = false});
  final bool focused, maximized, fullscreen;

  WindowState copyWith({bool? focused, bool? maximized, bool? fullscreen}) => WindowState(
    focused: focused ?? this.focused,
    maximized: maximized ?? this.maximized,
    fullscreen: fullscreen ?? this.fullscreen,
  );

  @override
  bool operator ==(Object other) =>
      other is WindowState &&
      other.focused == focused &&
      other.maximized == maximized &&
      other.fullscreen == fullscreen;

  @override
  int get hashCode => Object.hash(focused, maximized, fullscreen);
}

abstract class WindowControls {
  ValueListenable<WindowState> get state;
  Future<void> minimize();
  Future<void> toggleMaximize();
  Future<void> close();
  Future<void> startDrag();

  /// Linux: the system title bar setting (restart to apply), as the Electron app's tray option.
  Future<bool> systemTitleBar();
  Future<void> setSystemTitleBar(bool on);
}

/// Whether this platform gets our title bar at all (Windows and Linux; macOS keeps its traffic lights; phones none).
bool get drawsOwnTitleBar =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux);

class MethodChannelWindow implements WindowControls {
  MethodChannelWindow() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'state' && call.arguments is Map) {
        final m = call.arguments as Map;
        _state.value = _state.value.copyWith(
          focused: m['focused'] as bool?,
          maximized: m['maximized'] as bool?,
          fullscreen: m['fullscreen'] as bool?,
        );
      }
      return null;
    });
  }

  static const _channel = MethodChannel('cindrly/window');
  final _state = ValueNotifier(const WindowState());

  @override
  ValueListenable<WindowState> get state => _state;

  Future<T?> _call<T>(String m, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(m, args);
    } on MissingPluginException {
      return null; // a runner without the channel (tests, older builds)
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> minimize() => _call<void>('minimize');
  @override
  Future<void> toggleMaximize() => _call<void>('toggleMaximize');
  @override
  Future<void> close() => _call<void>('close');
  @override
  Future<void> startDrag() => _call<void>('startDrag');
  @override
  Future<bool> systemTitleBar() async => await _call<bool>('systemTitleBar') ?? false;
  @override
  Future<void> setSystemTitleBar(bool on) => _call<void>('setSystemTitleBar', on);
}

/// For tests and platforms without a window.
class FakeWindow implements WindowControls {
  final calls = <String>[];
  final _state = ValueNotifier(const WindowState());
  bool systemBar = false;

  void setState(WindowState s) => _state.value = s;

  @override
  ValueListenable<WindowState> get state => _state;
  @override
  Future<void> minimize() async => calls.add('minimize');
  @override
  Future<void> toggleMaximize() async {
    calls.add('toggleMaximize');
    _state.value = _state.value.copyWith(maximized: !_state.value.maximized);
  }

  @override
  Future<void> close() async => calls.add('close');
  @override
  Future<void> startDrag() async => calls.add('startDrag');
  @override
  Future<bool> systemTitleBar() async => systemBar;
  @override
  Future<void> setSystemTitleBar(bool on) async {
    calls.add('setSystemTitleBar($on)');
    systemBar = on;
  }
}
