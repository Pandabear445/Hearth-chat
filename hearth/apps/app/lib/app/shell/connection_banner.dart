// A14 (M4 spec §2.1, §5.6): the maintenance / restarting banner across the top of the main area, and the connection
// pill that appears only after 1.5 s without a connection (so a quick reconnect never flashes anything).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../ui/icons/icons.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../contracts/session.dart';

/// The words for a connection state, or null when there is nothing to say.
String? connectionLine(ConnectionStatus s, ServerConfig c) {
  if (c.maintenance != null && s != ConnectionStatus.online) return 'This server is down for maintenance';
  return switch (s) {
    ConnectionStatus.online => null,
    ConnectionStatus.connecting => 'Connecting…',
    ConnectionStatus.reconnecting => 'Reconnecting…',
    ConnectionStatus.unreachable => 'Can’t reach the server. Showing what’s saved on this device.',
    ConnectionStatus.maintenance => 'This server is down for maintenance',
    ConnectionStatus.restarting => 'The server is restarting…',
  };
}

class ConnectionBanner extends StatefulWidget {
  const ConnectionBanner({super.key, required this.session, this.delay = const Duration(milliseconds: 1500)});
  final Session session;
  final Duration delay;

  @override
  State<ConnectionBanner> createState() => _ConnectionBannerState();
}

class _ConnectionBannerState extends State<ConnectionBanner> {
  Timer? _timer;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    widget.session.connection.addListener(_changed);
    widget.session.config.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(ConnectionBanner old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session) {
      old.session.connection.removeListener(_changed);
      old.session.config.removeListener(_changed);
      widget.session.connection.addListener(_changed);
      widget.session.config.addListener(_changed);
      _changed();
    }
  }

  void _changed() {
    final s = widget.session.connection.value;
    final urgent = s == ConnectionStatus.maintenance || s == ConnectionStatus.restarting;
    if (s == ConnectionStatus.online) {
      _timer?.cancel();
      _timer = null;
      if (_shown && mounted) setState(() => _shown = false);
    } else if (urgent || widget.delay == Duration.zero) {
      _timer?.cancel();
      if (mounted) setState(() => _shown = true);
    } else {
      _timer ??= Timer(widget.delay, () {
        _timer = null;
        if (mounted) setState(() => _shown = true);
      });
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.session.connection.removeListener(_changed);
    widget.session.config.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = connectionLine(widget.session.connection.value, widget.session.config.value);
    if (!_shown || line == null) return const SizedBox.shrink();
    final t = context.tokens;
    final s = CindrlyText(t);
    final serious =
        widget.session.connection.value != ConnectionStatus.connecting &&
        widget.session.connection.value != ConnectionStatus.reconnecting;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('connection-banner'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        color: serious ? t.dangerFill : t.s3,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              serious ? CindrlyIcons.wifiOff : CindrlyIcons.refresh,
              size: 15,
              color: serious ? Colors.white : t.text2,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                line,
                style: s.metaStrong.copyWith(color: serious ? Colors.white : t.text2),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
