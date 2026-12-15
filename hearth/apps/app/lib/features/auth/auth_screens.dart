// The account screens A1–A7 and A9 (M4 spec §2.1), on one card that changes with [AuthController.stage]. Wording is
// the web client's (index.html #login-form / #register-form, app.js auth).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/account/account.dart';
import '../../ui/icons/icons.dart';
import '../../ui/layout/form_factor.dart';
import '../../ui/theme/text.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/basics.dart';
import 'auth_controller.dart';

/// Opens a page of the server's website in the system browser (never a WebView).
typedef OpenExternal = Future<void> Function(Uri url);

Future<void> openInBrowser(Uri url) async {
  await launchUrl(url, mode: LaunchMode.externalApplication);
}

class AuthFlow extends StatefulWidget {
  const AuthFlow({
    super.key,
    required this.controller,
    this.recentServers = const [],
    this.defaultServer = '',
    this.openExternal = openInBrowser,
    this.onCancel,
  });

  final AuthController controller;
  final List<String> recentServers;
  final String defaultServer;
  final OpenExternal openExternal;

  /// "Add account" from a signed-in app: back to the app (null on first run).
  final VoidCallback? onCancel;

  @override
  State<AuthFlow> createState() => _AuthFlowState();
}

class _AuthFlowState extends State<AuthFlow> {
  late final server = TextEditingController(text: widget.defaultServer);
  final username = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  final regCode = TextEditingController();
  final totp = TextEditingController();
  final usernameFocus = FocusNode();
  bool tos = false;

  AuthController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.addListener(_changed);
    usernameFocus.addListener(() {
      if (!usernameFocus.hasFocus && c.stage == AuthStage.signIn) c.checkRemembered(username.text);
    });
  }

  AuthStage? _last;
  void _changed() {
    if (!mounted) return;
    final s = c.stage;
    if (s != _last) {
      // Secrets leave the fields as soon as their step is over (spec §1.4).
      if (s == AuthStage.working || s == AuthStage.server || s == AuthStage.failed) {
        password.clear();
        confirm.clear();
        totp.clear();
      }
      if (s == AuthStage.twoFactor) totp.clear();
      _last = s;
    }
    setState(() {});
  }

  @override
  void dispose() {
    c.removeListener(_changed);
    for (final t in [server, username, password, confirm, regCode, totp]) {
      t.clear();
      t.dispose();
    }
    usernameFocus.dispose();
    super.dispose();
  }

  String? _err(AuthField f) => c.errorField == f ? c.error : null;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final phone = FormFactor.of(context).isPhone;
    final body = switch (c.stage) {
      AuthStage.server => _serverPicker(context),
      AuthStage.certificate => _certificate(context),
      AuthStage.certificateChanged => _certificateChanged(context),
      AuthStage.signIn => _signIn(context),
      AuthStage.twoFactor => _twoFactor(context),
      AuthStage.signUp => _signUp(context),
      AuthStage.working || AuthStage.failed => _progress(context),
    };
    final card = AutofillGroup(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_brand(context), const SizedBox(height: 20), body],
      ),
    );
    return Material(
      color: t.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: phone ? 16 : 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: phone
                  ? card
                  : DecoratedBox(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(Sizes.rXl), boxShadow: t.popShadow),
                      child: Material(
                        color: t.s1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Sizes.rXl),
                          side: BorderSide(color: t.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(padding: const EdgeInsets.fromLTRB(32, 28, 32, 28), child: card),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _brand(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final named = c.stage != AuthStage.server && c.origin != null;
    return Column(
      children: [
        FlameMark(size: 40, color: t.accent),
        const SizedBox(height: 10),
        Text(named ? c.config.name : 'Cindrly', style: s.display.copyWith(fontSize: 24), textAlign: TextAlign.center),
        if (named && c.config.tagline != null) ...[
          const SizedBox(height: 4),
          Text(
            c.config.tagline!,
            style: s.body.copyWith(color: t.text2),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }

  Widget _heading(BuildContext context, String title, [String? sub]) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: s.dialogTitle)),
          if (sub != null) ...[const SizedBox(height: 4), Text(sub, style: s.body.copyWith(color: t.text2))],
        ],
      ),
    );
  }

  Widget _formError(BuildContext context, AuthField? only) {
    final e = c.error;
    if (e == null || (c.errorField != null && c.errorField != only)) return const SizedBox.shrink();
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          e,
          key: const Key('form-error'),
          style: CindrlyText(t).body.copyWith(color: t.danger),
        ),
      ),
    );
  }

  Widget _link(String text, VoidCallback? onTap, {Key? key}) =>
      TextButton(key: key, onPressed: c.busy ? null : onTap, child: Text(text));

  Widget _serverLine(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(CindrlyIcons.server, size: 14, color: t.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(c.origin?.host ?? '', style: s.meta, overflow: TextOverflow.ellipsis),
          ),
          TextButton(
            key: const Key('change-server'),
            onPressed: c.busy ? null : c.changeServer,
            child: const Text('Change'),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------------------------------------- A1

  Widget _serverPicker(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final recent = widget.recentServers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(context, 'Choose a server', 'Type the address of the Cindrly server you use.'),
        LabeledField(
          fieldKey: const Key('server-field'),
          label: 'Server address',
          controller: server,
          hint: 'chat.example.com',
          error: _err(AuthField.server),
          keyboardType: TextInputType.url,
          autofillHints: const [AutofillHints.url],
          textInputAction: TextInputAction.go,
          autofocus: server.text.isEmpty,
          onSubmitted: (v) => c.chooseServer(v),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('server-continue'),
          label: 'Continue',
          busy: c.busy,
          onPressed: () => c.chooseServer(server.text),
        ),
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('RECENT', style: s.groupLabel),
          const SizedBox(height: 6),
          for (final r in recent)
            ListTile(
              dense: true,
              leading: Icon(CindrlyIcons.server, color: t.muted, size: 18),
              title: Text(Uri.tryParse(r)?.host ?? r, style: s.rowLabel),
              onTap: c.busy
                  ? null
                  : () {
                      server.text = r;
                      c.chooseServer(r);
                    },
            ),
        ],
        if (widget.onCancel != null) ...[const SizedBox(height: 8), _link('Cancel', widget.onCancel)],
      ],
    );
  }

  // ------------------------------------------------------------------------------------------------- A2

  Widget _fingerprint(BuildContext context, String hex, {Key? key}) {
    final t = context.tokens;
    final groups = fingerprintGroups(hex);
    return Semantics(
      label: 'Fingerprint ${groups.join(' ')}',
      child: ExcludeSemantics(
        child: Container(
          key: key,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: t.field,
            borderRadius: BorderRadius.circular(Sizes.rMd),
            border: Border.all(color: t.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var r = 0; r < groups.length; r += 4)
                Padding(
                  padding: EdgeInsets.only(top: r == 0 ? 0 : 6),
                  child: Wrap(
                    spacing: 12,
                    children: [
                      for (final g in groups.skip(r).take(4))
                        Text(g, style: CindrlyText(t).safety.copyWith(fontSize: 15)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _certificate(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final p = c.problem!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(context, 'Check this server’s certificate'),
        Text(
          'This device doesn’t trust the certificate of ${c.origin?.host}. If you run this server or its admin gave you '
          'this fingerprint, compare it before you go on. Trusting it means this device will only accept this exact '
          'certificate key for this server from now on.',
          style: s.body.copyWith(color: t.text2),
        ),
        const SizedBox(height: 14),
        Text('SHA-256 of the server’s public key', style: s.label),
        const SizedBox(height: 6),
        _fingerprint(context, p.presented, key: const Key('cert-fingerprint')),
        const SizedBox(height: 18),
        _formError(context, null),
        PrimaryButton(
          key: const Key('trust-cert'),
          label: 'Trust this server',
          busy: c.busy,
          onPressed: p.presented.isEmpty ? null : c.trustCertificate,
        ),
        const SizedBox(height: 8),
        _link('Cancel', c.changeServer, key: const Key('cert-cancel')),
      ],
    );
  }

  // ------------------------------------------------------------------------------------------------- A3

  Widget _certificateChanged(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    final p = c.problem!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoticeCard(
          tone: t.danger,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(CindrlyIcons.warning, color: t.danger),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text('This server’s certificate changed', style: s.title.copyWith(color: t.danger)),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${c.origin?.host} is showing a different certificate key from the one this device trusted. '
                      'Someone could be pretending to be the server, so Cindrly won’t connect. If the server’s admin '
                      'says they changed it, forget the old one under Accounts in Settings.',
                      style: s.body,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text('Trusted before', style: s.label),
        const SizedBox(height: 6),
        _fingerprint(context, p.pinned ?? '', key: const Key('cert-pinned')),
        const SizedBox(height: 12),
        Text('Presented now', style: s.label),
        const SizedBox(height: 6),
        _fingerprint(context, p.presented, key: const Key('cert-presented')),
        const SizedBox(height: 18),
        OutlinedButton(
          key: const Key('cert-other-server'),
          onPressed: c.changeServer,
          child: const Text('Choose another server'),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------------------------------------- A4

  String get _loginLabel => c.busy && c.step == SignInStep.keys ? 'Unlocking…' : 'Log in';

  Widget _robotLine(BuildContext context) {
    if (!c.robot) return const SizedBox.shrink();
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: t.muted)),
          const SizedBox(width: 8),
          Text('Checking you’re not a robot…', style: CindrlyText(t).meta),
        ],
      ),
    );
  }

  Widget _signIn(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    void submit() => c.login(username.text, password.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(context, 'Welcome back', 'Pull up a chair.'),
        LabeledField(
          fieldKey: const Key('username'),
          label: 'Username',
          controller: username,
          focusNode: usernameFocus,
          error: _err(AuthField.username),
          autofillHints: const [AutofillHints.username],
          textInputAction: TextInputAction.next,
          maxLength: 24,
          autofocus: true,
        ),
        const SizedBox(height: 14),
        PasswordField(
          fieldKey: const Key('password'),
          controller: password,
          error: _err(AuthField.password),
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => submit(),
        ),
        const SizedBox(height: 16),
        _formError(context, null),
        PrimaryButton(key: const Key('login'), label: _loginLabel, busy: c.busy && c.step == null, onPressed: submit),
        _robotLine(context),
        if (c.remembered)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'This device will be remembered',
              key: const Key('remembered'),
              style: s.meta,
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 10),
        _link(
          'Forgot your password?',
          () => widget.openExternal(c.origin!.replace(path: '/', fragment: 'forgot')),
          key: const Key('forgot'),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('New here?', style: s.body.copyWith(color: t.text2)),
            if (c.config.registrationOpen)
              _link('Create an account', c.toSignUp, key: const Key('to-register'))
            else
              Text(' This server isn’t taking new accounts.', style: s.body.copyWith(color: t.text2)),
          ],
        ),
        _serverLine(context),
      ],
    );
  }

  // ------------------------------------------------------------------------------------------------- A5

  Widget _twoFactor(BuildContext context) {
    void submit() => c.submitCode(totp.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          context,
          'Two-factor sign-in',
          c.useBackup ? 'Enter one of your backup codes.' : 'Enter the 6-digit code from your authenticator app.',
        ),
        LabeledField(
          key: ValueKey(c.useBackup),
          fieldKey: const Key('totp'),
          label: c.useBackup ? 'Backup code' : 'Two-factor code',
          controller: totp,
          error: _err(AuthField.totp),
          autofillHints: c.useBackup ? null : const [AutofillHints.oneTimeCode],
          keyboardType: c.useBackup ? TextInputType.text : TextInputType.number,
          inputFormatters: c.useBackup ? null : [FilteringTextInputFormatter.digitsOnly],
          maxLength: c.useBackup ? 24 : 6,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => submit(),
          autofocus: true,
          mono: true,
        ),
        const SizedBox(height: 16),
        _formError(context, null),
        PrimaryButton(
          key: const Key('totp-submit'),
          label: _loginLabel,
          busy: c.busy && c.step == null,
          onPressed: submit,
        ),
        _robotLine(context),
        const SizedBox(height: 8),
        _link(c.useBackup ? 'Use the code from my app' : 'Use a backup code instead', () {
          totp.clear();
          c.toggleBackup();
        }, key: const Key('totp-switch')),
        _link('Back', c.toSignIn, key: const Key('totp-back')),
      ],
    );
  }

  // ------------------------------------------------------------------------------------------------- A6

  Widget _signUp(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    void submit() => c.register(
      username: username.text,
      password: password.text,
      confirm: confirm.text,
      code: regCode.text,
      tos: tos,
    );
    final privacy = c.config.privacyUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          context,
          'Create your account',
          'Your password also locks your encryption key. After signing up, add an email and a recovery key in '
              'Settings so you can get back in if you forget it.',
        ),
        LabeledField(
          fieldKey: const Key('username'),
          label: 'Username',
          controller: username,
          error: _err(AuthField.username),
          helper: 'Letters, numbers, _ and . — you can set a fancy display name later.',
          autofillHints: const [AutofillHints.newUsername],
          textInputAction: TextInputAction.next,
          maxLength: 24,
          autofocus: true,
        ),
        const SizedBox(height: 14),
        PasswordField(
          fieldKey: const Key('password'),
          controller: password,
          error: _err(AuthField.password),
          helper: 'At least 8 characters.',
          newPassword: true,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 14),
        PasswordField(
          fieldKey: const Key('confirm'),
          label: 'Confirm password',
          controller: confirm,
          error: _err(AuthField.confirm),
          newPassword: true,
          textInputAction: c.config.registrationRequiresCode ? TextInputAction.next : TextInputAction.done,
        ),
        if (c.config.registrationRequiresCode) ...[
          const SizedBox(height: 14),
          LabeledField(
            fieldKey: const Key('reg-code'),
            label: 'Registration code',
            controller: regCode,
            error: _err(AuthField.code),
            helper: 'Ask whoever runs this server.',
          ),
        ],
        const SizedBox(height: 12),
        _formError(context, null),
        MergeSemantics(
          child: Row(
            children: [
              Checkbox(
                key: const Key('tos'),
                value: tos,
                isError: c.errorField == AuthField.tos,
                onChanged: (v) => setState(() => tos = v ?? false),
              ),
              Flexible(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('I agree to the ', style: s.body),
                    InkWell(
                      key: const Key('tos-link'),
                      onTap: () => widget.openExternal(c.origin!.replace(path: '/terms')),
                      child: Text(
                        'Terms of Service',
                        style: s.body.copyWith(color: t.accentInk, decoration: TextDecoration.underline),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (c.errorField == AuthField.tos) _formError(context, AuthField.tos),
        if (privacy != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('How this server handles your data: ', style: s.meta),
                InkWell(
                  key: const Key('privacy-link'),
                  onTap: () => widget.openExternal(Uri.parse(privacy)),
                  child: Text(
                    'Privacy policy',
                    style: s.meta.copyWith(color: t.accentInk, decoration: TextDecoration.underline),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        PrimaryButton(
          key: const Key('register'),
          label: c.busy && c.step == SignInStep.keys ? 'Creating your keys…' : 'Create account',
          busy: c.busy && c.step == null,
          onPressed: submit,
        ),
        _robotLine(context),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Already have an account?', style: s.body.copyWith(color: t.text2)),
            _link('Log in', c.toSignIn, key: const Key('to-login')),
          ],
        ),
        _serverLine(context),
      ],
    );
  }

  // ------------------------------------------------------------------------------------------------- A7

  Widget _progress(BuildContext context) {
    final t = context.tokens;
    final s = CindrlyText(t);
    if (c.stage == AuthStage.failed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(context, 'Setting up didn’t finish'),
          Text(c.error ?? 'Something went wrong.', key: const Key('form-error'), style: s.body),
          const SizedBox(height: 16),
          PrimaryButton(key: const Key('setup-retry'), label: 'Try again', onPressed: c.retry),
          const SizedBox(height: 8),
          OutlinedButton(key: const Key('setup-signout'), onPressed: c.cancel, child: const Text('Sign out')),
        ],
      );
    }
    final line = switch (c.step) {
      SignInStep.upgrade => 'Upgrading your account’s security…',
      SignInStep.loading => 'Loading your conversations…',
      _ => 'Opening your keys…',
    };
    return Column(
      children: [
        const SizedBox(height: 8),
        SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: t.accent)),
        const SizedBox(height: 16),
        Semantics(
          liveRegion: true,
          child: Text(
            line,
            key: const Key('setup-line'),
            style: s.body.copyWith(color: t.text2),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
