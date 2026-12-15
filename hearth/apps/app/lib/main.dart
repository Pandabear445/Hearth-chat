// Cindrly's native app (M4: the chat UI, hearth/docs/native-design/m4-ui-spec.md). Loads the Rust core, opens the
// device's accounts and shows the app; the M0 checks are in Settings → About → Diagnostics.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app_services.dart';
import 'app/bootstrap.dart';
import 'app/cindrly_app.dart';
import 'core/crypto/rust_core.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initRustCore();
  _fontLicences();
  final services = await AppServices.open(registerPackages: registerPackages);
  runApp(CindrlyApp(services: services));
}

/// The bundled fonts' licences, for Settings → About → Licences.
void _fontLicences() {
  const files = {
    'Figtree': 'assets/fonts/licenses/Figtree-OFL.txt',
    'Bricolage Grotesque': 'assets/fonts/licenses/BricolageGrotesque-OFL.txt',
    'JetBrains Mono': 'assets/fonts/licenses/JetBrainsMono-OFL.txt',
  };
  LicenseRegistry.addLicense(() async* {
    for (final e in files.entries) {
      yield LicenseEntryWithLineBreaks([e.key], await rootBundle.loadString(e.value));
    }
  });
}
