// TRUST's entry point (M4 spec §8.3). Called once per session from lib/app/bootstrap.dart, last. It replaces
// SHELL's stub ports and placeholders:
//   TrustPort (TrustService over the key manager), ModerationActions, ContentFilterPort (the word filter)
//   routes: SafetyLocation (S1), ReportLocation (S6)
//   settings: Privacy & safety (S10, S8, blocked people, A13); About slot: Terms (S9)
//   app gates: terms (A11, order 10), welcome (A15, order 20)
//   user actions: Verify encryption, Report, Block / Unblock; message action: Report message
//   header slot: the encryption badge (S2, S5, S3's Get verified); composer gate (S2, S3); decorator (binding)
//   the account's GroupKeys: the KeyRunner over cindrly-keys' KeyStore, replacing LegacyGroupKeys
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_services.dart';
import '../../app/contracts/contracts.dart';
import '../../core/filter/filter_service.dart';
import '../../core/keys/key_engine.dart';
import '../../core/keys/key_runner.dart';
import '../../core/moderation/moderation_service.dart';
import '../../core/store/secure_store.dart';
import '../../core/trust/trust_policy.dart';
import '../../core/trust/trust_service.dart';
import '../../ui/icons/icons.dart';
import '../moderation/report_page.dart';
import '../moderation/terms_and_account.dart';
import 'own_keys.dart';
import 'privacy_section.dart';
import 'safety_number_page.dart';

/// [engine] and [filterCore] are for tests that run without the Rust library (the app uses the account's KeyStore
/// and cindrly-filter).
void registerTrust(Session s, {KeyEngine? engine, FilterCore? filterCore, Schedule? schedule}) {
  final a = s.account;
  final runner = engine == null ? keyRunnerFor(a, schedule: schedule) : null;
  final keys = engine ?? runner?.engine;
  final policy = a.trust;

  // ---------------------------------------------------------------- trust (S1-S5, S10)
  TrustService? trust;
  if (keys != null) {
    trust = TrustService(
      engine: keys,
      api: s.api,
      db: s.db,
      myId: s.userId,
      changes: runner,
      warnings: runner?.warnings ?? const [],
      feed: policy is KeysTrustPolicy ? policy.feed : null,
      afterTrustChange: runner?.maintainShared,
      nowMs: s.clock.nowMs,
    );
    s.provide<TrustService>(trust);
    s.provide<TrustPort>(trust);
  }
  if (runner != null) {
    s.provide<KeyRunner>(runner);
    unawaited(runner.start(a).catchError((Object e) => runner.log.add('start: ${e.runtimeType}')));
  }
  final actions = s.service<TrustActions>();

  // ---------------------------------------------------------------- moderation (S6, S7, A11, A13)
  final mod = ModerationService(
    api: s.api,
    db: s.db,
    openOverlay: s.nav.openOverlay,
    afterDeleted: () async {
      // The server signed every session out: the next request says account_deleted, which wipes this device.
      try {
        await s.api.get('/bootstrap');
      } catch (_) {}
    },
  );
  s.provide<ModerationService>(mod);
  s.provide<ModerationActions>(mod);
  final boot = s.sync.lastBootstrap;
  final termsLoaded = ValueNotifier<bool>(boot != null);
  if (boot != null) {
    final t = boot['tosAccepted'];
    if (t is num) mod.tosAccepted.value = t.toInt();
  }
  unawaited(() async {
    if (boot != null) {
      await mod.takeBootstrap(boot);
    } else {
      await mod.load();
    }
    termsLoaded.value = true;
  }());
  s.sync.bootstrapHooks.add(mod.takeBootstrap);

  // ---------------------------------------------------------------- word filter (S8)
  final filter = FilterService(api: s.api, db: s.db, myId: s.userId, core: filterCore ?? const RustFilterCore());
  s.provide<FilterService>(filter);
  s.provide<ContentFilterPort>(filter);
  unawaited(() async {
    filter.identity = await a.secure.read(SecureKeys.identity);
    await filter.loadServers();
    await filter.load();
  }());
  Future<void> onEvent(String name, Object? data) async {
    if (name == 'wordfilter:changed') {
      final at = data is Map ? data['updatedAt'] : null;
      if (at is num) await filter.remoteChanged(at.toInt());
    } else if (name == 'server:wordfilter' || name.startsWith('server:')) {
      await filter.loadServers();
    }
  }

  s.sync.eventObservers.add(onEvent);
  s.sync.bootstrapHooks.add((_) => filter.loadServers());

  // ---------------------------------------------------------------- routes
  final r = s.registries;
  if (trust != null) {
    final t = trust;
    r.routes.register<SafetyLocation>(
      (context, l) => SafetyNumberPage(userId: l.userId, service: t, onClose: () => s.nav.closeOverlay(l)),
    );
  }
  r.routes.register<ReportLocation>(
    (context, l) => ReportPage(
      location: l,
      service: mod,
      instance: s.config.value.name,
      onClose: () => s.nav.closeOverlay(l),
      nameOf: (id) async => (await s.users.get(id))?.shownName ?? 'Someone',
    ),
  );

  // ---------------------------------------------------------------- settings
  r.settings.register(
    SettingsEntry(
      section: SettingsSection.privacy,
      title: 'Privacy & safety',
      icon: CindrlyIcons.shield,
      builder: (c) => PrivacySection(
        trust: trust,
        actions: actions,
        moderation: mod,
        filter: filter,
        stepUp: s.service<StepUp>(),
        username: s.username,
        users: s.users,
      ),
    ),
  );
  r.settings.addSlot(SettingsSection.about, (c) => TermsAboutRow(service: mod));

  // ---------------------------------------------------------------- gates
  final termsGate = TermsGate(s.config, mod.tosAccepted);
  final termsActive = _And(termsGate, termsLoaded);
  r.appGates.register(
    AppGate(
      id: 'terms',
      order: 10,
      active: termsActive,
      builder: (c) => TermsGatePage(service: mod, onLogOut: () => AppScope.of(c).sessions.signOut(s.accountKey)),
    ),
  );
  WelcomeGate? welcome;
  if (trust != null) {
    final w = welcome = WelcomeGate(s.db);
    unawaited(w.load());
    r.appGates.register(
      AppGate(
        id: 'welcome',
        order: 20,
        active: w.active,
        builder: (c) => WelcomeCard(
          onDone: () => unawaited(w.done()),
          onOwnNumber: () {
            unawaited(w.done());
            unawaited(actions.openSafetyNumber(s.userId));
          },
        ),
      ),
    );
  }

  TrustResetGate? reset;
  if (trust != null) {
    final g = reset = TrustResetGate(s.db);
    unawaited(g.load(refused: policy.storedStateRefused));
    r.appGates.register(
      AppGate(
        id: 'trust-reset',
        order: 15,
        active: g.active,
        builder: (c) => WelcomeCard(
          reset: true,
          onDone: () => unawaited(g.done()),
          onOwnNumber: () {
            unawaited(g.done());
            unawaited(actions.openSafetyNumber(s.userId));
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- menus
  bool other(UserActionContext c) => !c.isSelf && c.userId != s.userId;
  if (trust != null) {
    r.userActions.register(
      UserAction(
        id: 'trust.verify',
        label: 'Verify encryption',
        icon: CindrlyIcons.shield,
        visible: other,
        run: (context, c) => actions.openSafetyNumber(c.userId),
      ),
    );
  }
  r.userActions.register(
    UserAction(
      id: 'trust.report',
      label: 'Report',
      icon: CindrlyIcons.warning,
      danger: true,
      visible: other,
      run: (context, c) async => s.nav.openOverlay(ReportLocation(userId: c.userId, serverId: c.serverId)),
    ),
  );
  Future<String> nameOf(String id) async => (await s.users.get(id))?.shownName ?? 'Someone';
  r.userActions.register(
    UserAction(
      id: 'trust.block',
      label: 'Block',
      danger: true,
      visible: (c) => other(c) && !mod.blockedNow(c.userId),
      run: (context, c) async {
        final name = await nameOf(c.userId);
        if (context.mounted) await confirmBlock(context, mod, c.userId, name);
      },
    ),
  );
  r.userActions.register(
    UserAction(
      id: 'trust.unblock',
      label: 'Unblock',
      visible: (c) => other(c) && mod.blockedNow(c.userId),
      run: (context, c) async {
        final name = await nameOf(c.userId);
        if (context.mounted) await unblockNow(context, mod, c.userId, name);
      },
    ),
  );
  r.messageActions.register(
    MessageAction(
      id: 'trust.report-message',
      label: 'Report message',
      icon: CindrlyIcons.warning,
      danger: true,
      visible: (c) => !c.own,
      run: (context, c) async => s.nav.openOverlay(ReportLocation(messageId: c.messageId, userId: c.authorId)),
    ),
  );

  // ---------------------------------------------------------------- conversation
  if (trust != null) {
    final t = trust;
    r.headerSlots.register(
      HeaderSlot.encryption,
      (context, c) => EncryptionBadge(conversation: c, service: t, actions: actions),
    );
    r.composerGates.register((c) => t.watchConversation(c).map((x) => x.composerBlocked).distinct());
    r.decorators.register(
      (context, m) => StreamBuilder<BindingFlag?>(
        stream: t.bindingFlag(m.messageId),
        builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : BindingWarning(flag: snap.data!),
      ),
    );
  }

  s.onClose(() async {
    s.sync.eventObservers.remove(onEvent);
    await runner?.close();
    trust?.dispose();
    termsActive.dispose();
    termsGate.dispose();
    termsLoaded.dispose();
    welcome?.active.dispose();
    reset?.active.dispose();
    filter.dispose();
    mod.dispose();
  });
}

/// Both true.
class _And extends ChangeNotifier implements ValueListenable<bool> {
  _And(this.a, this.b) {
    a.addListener(notifyListeners);
    b.addListener(notifyListeners);
  }
  final ValueListenable<bool> a, b;
  @override
  bool get value => a.value && b.value;
  @override
  void dispose() {
    a.removeListener(notifyListeners);
    b.removeListener(notifyListeners);
    super.dispose();
  }
}
