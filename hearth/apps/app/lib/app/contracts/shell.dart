// What the shells offer the panes inside them (M4 spec §3.2–3.4): the member panel's open state (the conversation
// header's toggle, MESSAGES; the phone's swipe-left, LISTS) and the form factor's layout facts.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

abstract class ShellControls {
  /// Whether the member panel is showing: a column on desktop (remembered per device), floating over the
  /// conversation on tablets, a page over it on phones.
  ValueListenable<bool> get membersOpen;
  void toggleMembers([bool? open]);
}

class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required this.controls, required super.child});
  final ShellControls controls;

  static ShellControls of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<ShellScope>();
    assert(s != null, 'no ShellScope above this widget');
    return s!.controls;
  }

  static ShellControls? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellScope>()?.controls;

  @override
  bool updateShouldNotify(ShellScope old) => old.controls != controls;
}
