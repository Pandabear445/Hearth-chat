// The breakpoints (M4 spec §3.1): the web client's own (app.css media queries, js/device.js). This is the only place
// the numbers live; everything else asks FormFactor.of(context).
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

enum FormFactor {
  /// Width ≤ 760, or a touch platform held sideways (height ≤ 500): tab bar and a page stack.
  phone,

  /// 761–1240: rail, sidebar, main; the member panel floats over the conversation.
  tablet,

  /// Above 1240: four islands.
  desktop;

  static const phoneMax = 760.0;
  static const tabletMax = 1240.0;
  static const sidewaysPhoneMaxHeight = 500.0;

  /// 761–900: a floating panel takes the conversation's whole place.
  static const narrowTabletMax = 900.0;

  static FormFactor forSize(Size size, TargetPlatform platform) {
    final touch = platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    if (size.width <= phoneMax || (touch && size.height <= sidewaysPhoneMaxHeight)) return FormFactor.phone;
    if (size.width <= tabletMax) return FormFactor.tablet;
    return FormFactor.desktop;
  }

  static FormFactor of(BuildContext context) => forSize(MediaQuery.sizeOf(context), defaultTargetPlatform);

  bool get isPhone => this == FormFactor.phone;
  bool get isDesktop => this == FormFactor.desktop;
}

/// Whether the platform is a touch-first one (bigger targets, long-press menus, no title bar).
bool get isTouchPlatform =>
    defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
