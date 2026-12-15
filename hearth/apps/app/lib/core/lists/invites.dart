// Invite links and codes (L5): what the web's parseInvite accepts, and which links belong to this server so they
// open the join dialog inside the app instead of the browser (spec §6.4).

/// The code in an invite link or a bare code (app.js parseInvite: `(?:invite/)?([A-Za-z0-9]{6,16})/?$`), or ''.
String parseInvite(String v) {
  final m = RegExp(r'(?:invite/)?([A-Za-z0-9]{6,16})/?$').firstMatch(v.trim());
  return m?.group(1) ?? '';
}

/// The code when [url] is an invite link to [origin] itself (`<origin>/invite/<code>`), else null.
String? ownInviteCode(Uri origin, String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || !u.hasScheme) return null;
  if (u.scheme != origin.scheme || u.host.toLowerCase() != origin.host.toLowerCase() || u.port != origin.port) {
    return null;
  }
  final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.length != 2 || seg[0] != 'invite') return null;
  return RegExp(r'^[A-Za-z0-9]{6,16}$').hasMatch(seg[1]) ? seg[1] : null;
}

/// The link the web makes for a code (`${location.origin}/invite/${code}`).
String inviteLink(Uri origin, String code) => '${origin.origin}/invite/$code';
