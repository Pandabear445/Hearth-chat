// A small SVG path-data reader (M L H V C S Q A Z, absolute and relative), for the web client's own marks and icons,
// which are inline SVG (util.js icons, index.html boot-mark). Only the app's own constant paths go through it.
import 'dart:math' as math;
import 'dart:ui';

Path parseSvgPath(String d) {
  final path = Path();
  final tokens = RegExp(r'[MmLlHhVvCcSsQqAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?').allMatches(d).map((m) => m[0]!);
  final it = tokens.toList();
  var i = 0;
  var cmd = 'M';
  var cur = Offset.zero, start = Offset.zero, lastCtrl = Offset.zero;
  var lastWasCurve = false;
  double n() => double.parse(it[i++]);
  bool isCmd(String s) => RegExp(r'^[A-Za-z]$').hasMatch(s);
  while (i < it.length) {
    if (isCmd(it[i])) cmd = it[i++];
    final rel = cmd == cmd.toLowerCase();
    Offset pt(double x, double y) => rel ? cur + Offset(x, y) : Offset(x, y);
    switch (cmd.toUpperCase()) {
      case 'M':
        cur = pt(n(), n());
        start = cur;
        path.moveTo(cur.dx, cur.dy);
        cmd = rel ? 'l' : 'L'; // further pairs are line-tos
        lastWasCurve = false;
      case 'L':
        cur = pt(n(), n());
        path.lineTo(cur.dx, cur.dy);
        lastWasCurve = false;
      case 'H':
        final x = n();
        cur = Offset(rel ? cur.dx + x : x, cur.dy);
        path.lineTo(cur.dx, cur.dy);
        lastWasCurve = false;
      case 'V':
        final y = n();
        cur = Offset(cur.dx, rel ? cur.dy + y : y);
        path.lineTo(cur.dx, cur.dy);
        lastWasCurve = false;
      case 'C':
        final c1 = pt(n(), n()), c2 = pt(n(), n()), e = pt(n(), n());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, e.dx, e.dy);
        lastCtrl = c2;
        cur = e;
        lastWasCurve = true;
      case 'S':
        final c1 = lastWasCurve ? cur * 2 - lastCtrl : cur;
        final c2 = pt(n(), n()), e = pt(n(), n());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, e.dx, e.dy);
        lastCtrl = c2;
        cur = e;
        lastWasCurve = true;
      case 'Q':
        final c = pt(n(), n()), e = pt(n(), n());
        path.quadraticBezierTo(c.dx, c.dy, e.dx, e.dy);
        cur = e;
        lastWasCurve = false;
      case 'A':
        final rx = n(), ry = n(), rot = n(), large = n() != 0, sweep = n() != 0;
        final e = pt(n(), n());
        path.arcToPoint(
          e,
          radius: Radius.elliptical(rx, ry),
          rotation: rot * math.pi / 180,
          largeArc: large,
          clockwise: sweep,
        );
        cur = e;
        lastWasCurve = false;
      case 'Z':
        path.close();
        cur = start;
        lastWasCurve = false;
    }
  }
  return path;
}
