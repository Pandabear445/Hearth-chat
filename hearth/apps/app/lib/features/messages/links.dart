// A tap on a link (M4 spec §6.4): cindrly-render's safe_link decides. Open goes to the system browser, Confirm asks
// first ("Open link? <host> — <full url>", with the punycode when there is one), InApp opens this server's own
// invite or message link inside the app, Refuse says why nothing happened. The host shown is computed from the URL by
// Rust, never taken from the message.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/contracts/contracts.dart';
import '../../src/rust/api/render.dart' as r;
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/dialogs.dart';
import '../../ui/widgets/toaster.dart';

/// Opens a URL outside the app (the system browser). A service so tests can watch what would open.
abstract class LinkOpener {
  Future<void> open(Uri url);
}

class SystemLinkOpener implements LinkOpener {
  const SystemLinkOpener();
  @override
  Future<void> open(Uri url) async {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}

/// The host a link card shows under its text, computed from [url] by cindrly-render (the whole URL when it has no
/// host to show).
String cardHost(Session s, String url) {
  final h = r
      .safeLink(
        url: url,
        ctx: r.LinkCtx(origin: s.origin.toString()),
      )
      .hostLabel;
  return h.isEmpty ? url : h;
}

Future<void> tapLink(BuildContext context, Session s, String url) async {
  final v = r.safeLink(
    url: url,
    ctx: r.LinkCtx(origin: s.origin.toString()),
  );
  if (!context.mounted) return;
  switch (v.action) {
    case r.LinkAction.open:
      await s.service<LinkOpener>().open(Uri.parse(v.url));
    case r.LinkAction.confirm:
      final ok = await _confirmLink(context, v);
      if (ok == true) await s.service<LinkOpener>().open(Uri.parse(v.url));
    case r.LinkAction.inApp:
      _inApp(context, s, Uri.parse(v.url));
    case r.LinkAction.refuse:
      Toaster.maybeOf(context)?.show('This link can’t be opened: it doesn’t look safe.', kind: ToastKind.error);
  }
}

void _inApp(BuildContext context, Session s, Uri u) {
  final frag = u.fragment;
  if (frag.startsWith('m/')) {
    // A jump to a message: the conversation is found from the database when it is stored here.
    final id = frag.substring(2);
    s.db.select(s.db.messages).get().then((rows) {
      final m = rows.where((x) => x.id == id).firstOrNull;
      if (m == null) {
        if (context.mounted) Toaster.maybeOf(context)?.show('That message isn’t loaded here yet.');
        return;
      }
      final ConversationRef c = m.kind == 'd'
          ? DmRef(m.conversationId)
          : ChannelRef(m.serverId ?? '', m.conversationId);
      s.nav.go(MessageLocation(c, id));
    });
    return;
  }
  if (u.path.startsWith('/invite/')) {
    s.nav.openOverlay(InviteLocation(u.pathSegments.last));
    return;
  }
  if (frag.startsWith('c/')) {
    final id = frag.substring(2);
    s.db.select(s.db.channels).get().then((rows) {
      final c = rows.where((x) => x.id == id).firstOrNull;
      if (c != null) s.nav.go(ChannelLocation(c.serverId, c.id));
    });
  }
}

Future<bool?> _confirmLink(BuildContext context, r.LinkVerdict v) => showCindrlyModal<bool>(
  context,
  title: 'Open link?',
  builder: (c) {
    final t = c.tokens;
    final text = CindrlyText(t);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(v.hostLabel, key: const Key('link-host'), style: text.messageName),
        if (v.punycode != null) Text(v.punycode!, style: text.code.copyWith(color: t.muted)),
        const SizedBox(height: 6),
        SelectableText(v.url, style: text.small),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: v.url));
                Navigator.pop(c, false);
              },
              style: ButtonStyle(foregroundColor: WidgetStatePropertyAll(t.text2)),
              child: const Text('Copy link'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const Key('link-open'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Open'),
            ),
          ],
        ),
      ],
    );
  },
);
