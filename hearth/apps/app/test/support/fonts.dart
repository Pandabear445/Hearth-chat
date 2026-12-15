// Loads the bundled fonts for widget and golden tests (M4 spec §7.1): the app's families from assets/fonts, the
// test-only monochrome Noto Emoji, and Flutter's Material Icons from the SDK the test runs on.
import 'dart:io';

import 'package:flutter/services.dart';

bool _loaded = false;

Future<void> loadAppFonts() async {
  if (_loaded) return;
  _loaded = true;
  const families = {
    'Figtree': ['assets/fonts/Figtree.ttf', 'assets/fonts/Figtree-Italic.ttf'],
    'FigtreeExt': ['assets/fonts/FigtreeExt.ttf', 'assets/fonts/FigtreeExt-Italic.ttf'],
    'Bricolage': ['assets/fonts/Bricolage.ttf'],
    'BricolageExt': ['assets/fonts/BricolageExt.ttf'],
    'CindrlyMono': ['assets/fonts/CindrlyMono.ttf'],
    'CindrlyMonoExt': ['assets/fonts/CindrlyMonoExt.ttf'],
    'NotoEmoji': ['test/support/fonts/NotoEmoji-Regular.ttf'],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final f in e.value) {
      loader.addFont(_bytes(File(f)));
    }
    await loader.load();
  }
  final icons = _materialIcons();
  if (icons != null) {
    await (FontLoader('MaterialIcons')..addFont(_bytes(icons))).load();
  }
}

Future<ByteData> _bytes(File f) async => ByteData.sublistView(Uint8List.fromList(await f.readAsBytes()));

/// The SDK's MaterialIcons-Regular.otf: FLUTTER_ROOT when the tool sets it, else found from flutter_tester's path
/// (`<sdk>/bin/cache/artifacts/engine/<platform>/flutter_tester`).
File? _materialIcons() {
  const rel = 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && File('$root/$rel').existsSync()) return File('$root/$rel');
  var d = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 6; i++) {
    final f = File('${d.path}/$rel');
    if (f.existsSync()) return f;
    d = d.parent;
  }
  return null;
}
