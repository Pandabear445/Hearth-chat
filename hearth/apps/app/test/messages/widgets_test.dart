// MESSAGES' screens (M4 spec §7.2): the conversation pane with its rows, placeholders, composer, reply and edit bars,
// actions, reactions, links and typing, on desktop and phone, with the real Rust core rendering.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cindrly/app/contracts/contracts.dart';
import 'package:cindrly/app/platform/window.dart';
import 'package:cindrly/core/messages/files.dart' show PickedFile;
import 'package:cindrly/core/messages/models.dart' show FileRef;
import 'package:cindrly/features/attachments/attachments.dart' show openViewer;
import 'package:cindrly/core/store/database.dart'
    show ChannelsCompanion, MessagesCompanion, ReadStatesCompanion, UsersCompanion;
import 'package:cindrly/features/composer/composer.dart' show composerRest;
import 'package:cindrly/core/sync/reducers/messages.dart' show timerKey;
import 'package:cindrly/features/messages/conversation.dart';
import 'package:cindrly/features/messages/message_list.dart' show dayLabel, timerWords, unreadBarWords;
import 'package:cindrly/ui/theme/tokens.dart';
import 'package:cindrly/ui/widgets/basics.dart' show IconBtn;
import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/golden.dart';
import '../support/harness.dart';
import 'support.dart';

const channel = ChannelRef(MessagesWorld.serverId, MessagesWorld.channelId);

/// A fixed past day, so labels don't depend on today (beyond "not this year").
final day = DateTime(2025, 3, 4, 9, 30).millisecondsSinceEpoch;

Future<MessagesWorld> pumpPane(
  WidgetTester tester, {
  TestFF ff = TestFF.desktop,
  Brightness brightness = Brightness.dark,
  ConversationRef ref = channel,
  List<Map<String, dynamic>> history = const [],
  bool more = false,
  FutureOr<void> Function(MessagesWorld w)? setup,
  String? jumpTo,
  bool resize = true,
}) async {
  if (resize) useWindow(tester, ff.size);
  final w = (await tester.runAsync(() async {
    final w = await MessagesWorld.create();
    w.http.route = (r) {
      if (r.method == 'GET' && r.url.path.endsWith('/messages')) {
        return json(200, {'messages': history, 'hasMore': more, 'hasNewer': false, 'timerEvents': []});
      }
      return json(404, {'error': 'Not found.'});
    };
    await setup?.call(w);
    return w;
  }))!;
  await tester.pumpWidget(
    TestFrame(
      world: w.world,
      session: w.s,
      brightness: brightness,
      child: Scaffold(
        body: Builder(
          builder: (context) => ColoredBox(
            color: context.tokens.s2,
            child: ConversationPane(key: ValueKey(ref), conversation: ref, jumpTo: jumpTo),
          ),
        ),
      ),
    ),
  );
  await drain(tester);
  return w;
}

/// Lets the real async work (the database, the Rust core, the fake server) and the fake-time work that waits on it
/// take turns until [until] holds or the rounds run out, then settles frames.
Future<void> drain(WidgetTester tester, {int rounds = 40, bool Function()? until}) async {
  for (var i = 0; i < rounds && !(until?.call() ?? false); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pump(const Duration(milliseconds: 400));
}

/// Unmounts the pane and closes the session with the frames still turning, so nothing it started is left pending.
Future<void> finish(WidgetTester tester, MessagesWorld w) async {
  await tester.pumpWidget(const SizedBox());
  var done = false;
  unawaited(w.dispose().whenComplete(() => done = true));
  await drain(tester, rounds: 200, until: () => done);
  expect(done, isTrue, reason: 'the session closed');
}

/// A widget test with a MESSAGES world, closed at the end whatever happens.
void paneTest(
  String name,
  Future<void> Function(WidgetTester tester, Holder h) body, {
  TargetPlatformVariant? variant,
}) {
  testWidgets(name, (tester) async {
    final h = Holder();
    try {
      await body(tester, h);
    } finally {
      if (h.w != null) await finish(tester, h.w!);
    }
  }, variant: variant ?? TargetPlatformVariant.only(TargetPlatform.macOS));
}

class Holder {
  MessagesWorld? w;
}

List<Map<String, dynamic>> sampleHistory() => [
  MessagesWorld.channelRow(sid(day), 'Morning! Anyone up for **code review**?', at: day),
  MessagesWorld.channelRow(sid(day, 1), 'Here is the link: https://example.com/pr/42', at: day + 60000),
  MessagesWorld.channelRow(sid(day, 2), 'On it @robin', author: 'u_kit', at: day + 120000),
  MessagesWorld.channelRow(
    sid(day, 3),
    'Thanks!',
    author: 'u_robin',
    at: day + 180000,
    replyTo: sid(day, 2),
    reactions: [
      {
        'emoji': '🎉',
        'userIds': ['u_ash', 'u_robin'],
      },
    ],
  ),
];

void main() {
  setUpAll(loadRust);

  paneTest('history shows with the welcome, day divider, grouping, reply line and reactions', (tester, h) async {
    h.w = await pumpPane(tester, history: sampleHistory());
    expect(find.byKey(const Key('welcome')), findsOneWidget);
    expect(find.text('Welcome to #general'), findsOneWidget);
    expect(find.text(dayLabel(DateTime.fromMillisecondsSinceEpoch(day), DateTime.now())), findsOneWidget);
    expect(find.byKey(Key('reaction-${sid(day, 3)}-🎉')), findsOneWidget);
    expect(find.textContaining('code review', findRichText: true), findsOneWidget);
  });

  paneTest('placeholders: needs a newer app, could not be decrypted', (tester, h) async {
    h.w = await pumpPane(
      tester,
      history: [
        MessagesWorld.channelRow(sid(day), 'x', at: day, ciphertext: 'c9:AAAAAAAAAAAAAAAAAAAAAAAA'),
        MessagesWorld.channelRow(sid(day, 1), 'x', at: day + 1000, ciphertext: 'c2:@@@@'),
      ],
    );
    expect(find.textContaining('This message needs a newer version of Cindrly.', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('This message could not be decrypted on this device.', findRichText: true),
      findsOneWidget,
    );
    await tester.tapOnText(find.textRange.ofSubstring('Learn more'));
    await tester.pumpAndSettle();
    expect(find.text('Needs a newer version'), findsOneWidget);
  });

  paneTest('Enter sends on desktop; the pending copy shows at once and the field clears', (tester, h) async {
    final w = h.w = await pumpPane(tester);
    Map<String, dynamic>? posted;
    w.http.route = (r) {
      if (r.method == 'POST') {
        posted = r.body! as Map<String, dynamic>;
        return json(200, {
          'id': sid(day + 999),
          'channelId': MessagesWorld.channelId,
          'serverId': MessagesWorld.serverId,
          'authorId': 'u_robin',
          'ciphertext': posted!['ciphertext'],
          'epoch': 1,
          'createdAt': w.s.clock.nowMs(),
          'nonce': posted!['nonce'],
        });
      }
      return json(200, {'messages': [], 'hasMore': false, 'hasNewer': false});
    };
    await tester.tap(find.byKey(const Key('composer-field')));
    await tester.enterText(find.byKey(const Key('composer-field')), 'hello from the app');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await drain(tester);
    expect(posted, isNotNull);
    expect(utf8.decode(base64Decode((posted!['ciphertext'] as String).substring(3))), contains('hello from the app'));
    expect(find.textContaining('hello from the app', findRichText: true), findsOneWidget);
    final field = tester.widget<TextField>(find.byKey(const Key('composer-field')));
    expect(field.controller!.text, isEmpty);
  });

  test('words typed while a message is still being prepared stay in the composer', () {
    expect(composerRest('first', 'first'), '');
    expect(composerRest('first', 'first and the next thought'), 'and the next thought');
    expect(composerRest('first', 'something else'), 'something else');
    expect(composerRest('', 'typed while the files staged'), 'typed while the files staged');
  });

  paneTest('a reply to someone with a very long name fits a small phone at 200% text', (tester, h) async {
    // 320 px wide: the header, the day divider and the reply line all have to give way.
    useWindow(tester, const Size(320, 640), textScale: 2);
    h.w = await pumpPane(
      tester,
      resize: false,
      history: sampleHistory(),
      setup: (w) => (w.s.db.update(w.s.db.users)..where((u) => u.id.equals('u_kit'))).write(
        const UsersCompanion(displayName: Value('Kit of the Very Long Name That Goes On and On Forever')),
      ),
    );
    expect(tester.takeException(), isNull, reason: 'the header grows and the reply line shortens; nothing overflows');
    expect(find.textContaining('@Kit of the Very', findRichText: true), findsOneWidget);
  });

  paneTest('reply bar, Escape cancels; Up edits the last own message', (tester, h) async {
    final w = h.w = await pumpPane(tester, history: sampleHistory());
    // Hovering a row shows its toolbar.
    final row = find.byKey(Key('msg-${sid(day, 2)}'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getTopLeft(row) + const Offset(400, 20));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await tester.tap(find.byTooltip('Reply').first);
    await tester.pump();
    expect(find.byKey(const Key('reply-bar')), findsOneWidget);
    expect(find.textContaining('Replying to', findRichText: true), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('reply-bar')), findsNothing);

    Map<String, dynamic>? patched;
    w.http.route = (r) {
      if (r.method == 'PATCH') {
        patched = r.body! as Map<String, dynamic>;
        return json(200, {
          ...MessagesWorld.channelRow(
            sid(day, 3),
            'Thanks a lot!',
            author: 'u_robin',
            at: day + 180000,
            replyTo: sid(day, 2),
          ),
          'ciphertext': patched!['ciphertext'],
          'editedAt': day + 200000,
        });
      }
      return json(404, {});
    };
    await tester.tap(find.byKey(const Key('composer-field')));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await drain(tester);
    expect(find.byKey(const Key('edit-bar')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('composer-field')), 'Thanks a lot!');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await drain(tester);
    expect(patched, isNotNull);
    expect(find.text('(edited)'), findsOneWidget);
  });

  paneTest('a reaction chip toggles through the server', (tester, h) async {
    final w = h.w = await pumpPane(tester, history: sampleHistory());
    String? path;
    w.http.route = (r) {
      path = r.url.path;
      return json(200, {
        'messageId': sid(day, 3),
        'reactions': [
          {
            'emoji': '🎉',
            'userIds': ['u_ash'],
          },
        ],
      });
    };
    await tester.tap(find.byKey(Key('reaction-${sid(day, 3)}-🎉')));
    await drain(tester);
    expect(path, '/api/messages/${sid(day, 3)}/reactions');
    final m = (await tester.runAsync(() => w.svc.queries.get(sid(day, 3))))!;
    expect(m.reactions.single.mine('u_robin'), isFalse);
  });

  paneTest('links: an http link asks first, then opens through the system', (tester, h) async {
    final w = h.w = await pumpPane(
      tester,
      history: [MessagesWorld.channelRow(sid(day), 'see http://plain.example/x', at: day)],
    );
    final body = find.textContaining('plain.example', findRichText: true);
    expect(body, findsOneWidget);
    // Tap the link span: the text's end is the URL.
    await tester.tapOnText(find.textRange.ofSubstring('http://plain.example/x'));
    await tester.pumpAndSettle();
    expect(find.text('Open link?'), findsOneWidget);
    expect(find.byKey(const Key('link-host')), findsOneWidget);
    await tester.tap(find.byKey(const Key('link-open')));
    await tester.pumpAndSettle();
    expect(w.links.opened.single.toString(), 'http://plain.example/x');
  });

  paneTest('a link card always shows the host read from its URL, whatever the sender’s preview says', (
    tester,
    h,
  ) async {
    h.w = await pumpPane(
      tester,
      history: [
        MessagesWorld.channelRow(
          sid(day),
          'invoice attached https://paypa1-billing.com/x',
          at: day,
          extra: {
            'l': [
              {'v': 1, 'url': 'https://paypa1-billing.com/x', 'site': 'PayPal', 'title': 'Sign in to PayPal'},
            ],
          },
        ),
        MessagesWorld.channelRow(
          sid(day, 1),
          'read https://www.bbc.co.uk/news/a',
          author: 'u_kit',
          at: day + 1000,
          extra: {
            'l': [
              {'v': 1, 'url': 'https://www.bbc.co.uk/news/a', 'title': 'No site given'},
            ],
          },
        ),
      ],
    );
    expect(find.text('PayPal'), findsOneWidget);
    expect(find.text('No site given', findRichText: true), findsOneWidget);
    final hosts = tester.widgetList<Text>(find.byKey(const Key('link-card-host'))).map((t) => t.data).toList();
    expect(hosts, unorderedEquals(['paypa1-billing.com', 'bbc.co.uk']));
    // With no site, the source line is the host as well.
    expect(find.text('bbc.co.uk'), findsNWidgets(2));
  });

  paneTest('messages are marked read only while the window is focused; focus coming back marks them', (
    tester,
    h,
  ) async {
    final read = _ReadLog();
    h.w = await pumpPane(
      tester,
      history: sampleHistory(),
      setup: (w) {
        w.s.provide<ListsActions>(read);
        w.world.window.setState(const WindowState(focused: false));
      },
    );
    expect(read.ids, isEmpty, reason: 'the window is behind another one');
    h.w!.world.window.setState(const WindowState());
    await drain(tester);
    expect(read.ids, [sid(day, 3)]);
  });

  paneTest('a message with files shows its upload, waits while offline, and Cancel drops it', (tester, h) async {
    final w = h.w = await pumpPane(tester);
    w.blobs.route = (r) => throw const SocketException('offline');
    late String nonce;
    await tester.runAsync(() async {
      nonce = await w.svc.outbox.send(
        channel,
        'the clip',
        files: [PickedFile(name: 'clip.bin', type: 'application/octet-stream', bytes: Uint8List(10))],
      );
    });
    await drain(tester);
    expect(find.text('Waiting to send…'), findsOneWidget);
    w.svc.outbox.progress.value = {nonce: .42};
    await tester.pump();
    expect(find.text('Uploading… 42%'), findsOneWidget);
    expect(find.byKey(Key('upload-progress-$nonce')), findsOneWidget);
    await tester.tap(find.byKey(Key('cancel-$nonce')));
    await drain(tester);
    expect(find.text('the clip', findRichText: true), findsNothing);
    w.svc.outbox.progress.value = const {};
  });

  paneTest('a read-only channel says so in place of the composer; a writable one does not', (tester, h) async {
    final w = h.w = await pumpPane(
      tester,
      setup: (w) => (w.s.db.update(w.s.db.channels)..where((c) => c.id.equals(MessagesWorld.channelId))).write(
        ChannelsCompanion(json: Value(jsonEncode({'perms': 1}))), // view only, no Send messages
      ),
    );
    expect(find.byKey(const Key('composer-gate')), findsOneWidget);
    expect(find.textContaining('You can read #general but you don’t have permission'), findsWidgets);
    expect(tester.widget<IconBtn>(find.byKey(const Key('composer-send'))).onPressed, isNull);
    await tester.runAsync(
      () => (w.s.db.update(w.s.db.channels)..where((c) => c.id.equals(MessagesWorld.channelId))).write(
        ChannelsCompanion(json: Value(jsonEncode({'perms': 3}))),
      ),
    );
    await drain(tester);
    expect(find.byKey(const Key('composer-gate')), findsNothing);
  });

  test('the unread bar counts what is new and says since when', () {
    final now = DateTime(2025, 3, 4, 18);
    expect(unreadBarWords(2, DateTime(2025, 3, 4, 9, 31), now), '2 new messages since 9:31 AM');
    expect(unreadBarWords(1, DateTime(2025, 3, 3, 21, 5), now), '1 new message since yesterday at 9:05 PM');
    expect(unreadBarWords(3, DateTime(2025, 2, 1, 8), now), '3 new messages since February 1 at 8:00 AM');
    expect(unreadBarWords(120, null, now), '50+ new messages');
    expect(unreadBarWords(0, null, now), 'You have new messages');
  });

  paneTest('the unread bar shows the count, and Mark as read marks the whole conversation read', (tester, h) async {
    final read = _ReadLog();
    h.w = await pumpPane(
      tester,
      history: sampleHistory(),
      setup: (w) async {
        w.s.provide<ListsActions>(read);
        await w.s.db
            .into(w.s.db.readStates)
            .insert(
              ReadStatesCompanion.insert(
                conversationId: MessagesWorld.channelId,
                lastReadId: Value(sid(day, 1)),
                unread: const Value(2),
              ),
            );
      },
    );
    expect(find.byKey(const Key('unread-bar')), findsOneWidget);
    final words = tester.widget<Text>(find.byKey(const Key('unread-words'))).data!;
    expect(words, '2 new messages since March 4, 2025 at 9:32 AM');
    await tester.tap(find.descendant(of: find.byKey(const Key('unread-bar')), matching: find.text('Mark as read')));
    await drain(tester);
    expect(find.byKey(const Key('unread-bar')), findsNothing);
    expect(read.whole, [channel], reason: 'the whole conversation (threads too), not just the newest row on screen');
  });

  paneTest('a composer gate stops sending and says why', (tester, h) async {
    h.w = await pumpPane(
      tester,
      setup: (w) => w.s.registries.composerGates.register((c) => Stream.value('Waiting for the server key…')),
    );
    expect(find.byKey(const Key('composer-gate')), findsOneWidget);
    expect(tester.widget<IconBtn>(find.byKey(const Key('composer-send'))).onPressed, isNull);
  });

  paneTest('typing line and the timer line', (tester, h) async {
    final w = h.w = await pumpPane(
      tester,
      history: sampleHistory(),
      setup: (w) => w.s.db.setMeta(timerKey(MessagesWorld.channelId), '3600'),
    );
    // Events go through Sync's queue, which runs in the test's fake time: started here, then drained.
    unawaited(w.s.sync.apply('typing', {'channelId': MessagesWorld.channelId, 'userId': 'u_ash'}));
    await drain(tester);
    expect(find.text('Ash is typing…'), findsOneWidget);
    unawaited(
      w.s.sync.apply('disappear:update', {
        'channelId': MessagesWorld.channelId,
        'id': 'e1',
        'seconds': 86400,
        'prev': 3600,
        'by': 'u_ash',
        'at': day + 1,
      }),
    );
    await drain(tester);
    expect(find.text('Ash set messages to disappear after ${timerWords(86400)}.'), findsOneWidget);
    w.svc.typing.stop(MessagesWorld.channelId, 'u_ash');
    await drain(tester);
  });

  paneTest('a failed send shows Retry and Delete', (tester, h) async {
    final w = h.w = await pumpPane(tester);
    w.http.route = (r) => r.method == 'POST'
        ? json(403, {'error': 'You don’t have permission to send messages here.'})
        : json(200, {'messages': [], 'hasMore': false});
    await tester.enterText(find.byKey(const Key('composer-field')), 'blocked');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await drain(tester);
    expect(find.textContaining('Couldn’t send.'), findsOneWidget);
    final del = find.textContaining('Delete');
    expect(del, findsWidgets);
    await tester.tap(find.byWidgetPredicate((x) => x.key is Key && '${x.key}'.contains('discard-')));
    await drain(tester);
    expect(find.textContaining('blocked', findRichText: true), findsNothing);
  });

  paneTest('phone: long-press sheet, swipe right replies, Back in the header', (tester, h) async {
    h.w = await pumpPane(tester, ff: TestFF.phone, history: sampleHistory());
    expect(find.byTooltip('Back'), findsOneWidget);
    final row = find.byKey(Key('msg-${sid(day, 2)}'));
    final at = tester.getTopLeft(row) + const Offset(320, 38); // the body line, clear of the time's tooltip
    await tester.longPressAt(at);
    await tester.pumpAndSettle();
    expect(find.text('Copy text'), findsOneWidget);
    await tester.tapAt(const Offset(195, 40)); // outside the sheet
    await tester.pumpAndSettle();
    expect(find.text('Copy text'), findsNothing);

    final g = await tester.startGesture(at);
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(15, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reply-bar')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  paneTest('a DM: avatar header, DM welcome, placeholder text', (tester, h) async {
    h.w = await pumpPane(
      tester,
      ref: const DmRef(MessagesWorld.dmId),
      history: [
        {...MessagesWorld.channelRow(sid(day), 'hey robin', at: day), 'dmId': MessagesWorld.dmId},
      ],
    );
    expect(find.text('This is the start of your conversation with Ash.'), findsOneWidget);
    final field = tester.widget<TextField>(find.byKey(const Key('composer-field')));
    expect(field.decoration!.hintText, 'Message @Ash');
  });

  paneTest('tap targets and labels', (tester, h) async {
    final handle = tester.ensureSemantics();
    h.w = await pumpPane(tester, history: sampleHistory());
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    // Send, Attach files, Emoji…: each labelled button can be activated (the guideline skips nodes with no tap).
    final (:buttons, :missing) = semanticButtons(tester);
    expect(buttons, containsAll(['Attach files', 'Emoji']));
    expect(missing, isEmpty);
    handle.dispose();
  });

  // Goldens (M4 spec §7.1). Each case closes its session after the capture.
  Future<void> golden(
    WidgetTester tester,
    GoldenCase c, {
    ConversationRef ref = channel,
    required List<Map<String, dynamic>> history,
  }) async {
    final w = await pumpPane(tester, ff: c.ff, brightness: c.brightness, ref: ref, history: history, resize: false);
    addTearDown(() => finish(tester, w));
  }

  goldenMatrix('messages-channel', (tester, c) => golden(tester, c, history: sampleHistory()));
  goldenMatrix(
    'messages-dm',
    (tester, c) => golden(
      tester,
      c,
      ref: const DmRef(MessagesWorld.dmId),
      history: [
        {
          ...MessagesWorld.channelRow(sid(day), 'hey robin, did the _photos_ upload?', at: day),
          'dmId': MessagesWorld.dmId,
        },
        {
          ...MessagesWorld.channelRow(sid(day, 1), 'Yes! `all 42` of them', author: 'u_robin', at: day + 90000),
          'dmId': MessagesWorld.dmId,
        },
      ],
    ),
    textScaleVariant: false,
  );
  goldenMatrix('composer-reply', (tester, c) async {
    await golden(tester, c, history: sampleHistory());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getTopLeft(find.byKey(Key('msg-${sid(day, 2)}'))) + const Offset(400, 20));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await tester.tap(find.byTooltip('Reply').first);
    await mouse.moveTo(const Offset(5, 5));
    await tester.enterText(find.byKey(const Key('composer-field')), 'Sounds good, @kit');
    await drain(tester);
  }, formFactors: const [TestFF.desktop]);
  goldenMatrix(
    'messages-files',
    (tester, c) => golden(
      tester,
      c,
      history: [
        MessagesWorld.channelRow(
          sid(day),
          'The notes from Tuesday',
          at: day,
          files: [
            {
              'url': '/uploads/a1b2c3d4.bin',
              'name': 'meeting-notes.pdf',
              'type': 'application/pdf',
              'size': 248000,
              'k': 'AAAA',
            },
            {'url': '/uploads/e5f6a7b8.bin', 'name': 'standup.m4a', 'type': 'audio/mp4', 'size': 1900000, 'k': 'AAAA'},
          ],
          expiresAt: DateTime.now().add(const Duration(hours: 3, minutes: 30)).millisecondsSinceEpoch,
        ),
      ],
    ),
    formFactors: const [TestFF.desktop, TestFF.phone],
    textScaleVariant: false,
  );
  goldenMatrix(
    'messages-placeholders',
    (tester, c) => golden(
      tester,
      c,
      history: [
        MessagesWorld.channelRow(sid(day), 'x', at: day, ciphertext: 'c9:AAAAAAAAAAAAAAAAAAAAAAAA'),
        MessagesWorld.channelRow(sid(day, 1), 'x', author: 'u_kit', at: day + 1000, ciphertext: 'c2:@@@@'),
        MessagesWorld.channelRow(sid(day, 2), '||the ending|| was great', author: 'u_robin', at: day + 2000),
      ],
    ),
    formFactors: const [TestFF.desktop, TestFF.phone],
    textScaleVariant: false,
  );

  // The sizes between the main three: an iPad upright and a phone sideways (§3.1).
  goldenMatrix(
    'messages-channel',
    (tester, c) => golden(tester, c, history: sampleHistory()),
    formFactors: TestFF.between,
    textScaleVariant: false,
  );

  // The list's own states: a new conversation (empty), history that could not load, and a message waiting for the
  // connection (offline).
  goldenMatrix(
    'messages-empty',
    (tester, c) => golden(tester, c, history: const []),
    formFactors: const [TestFF.desktop, TestFF.phone],
    textScaleVariant: false,
  );
  goldenMatrix(
    'messages-error',
    (tester, c) async {
      final w = await pumpPane(
        tester,
        ff: c.ff,
        brightness: c.brightness,
        resize: false,
        setup: (w) => w.http.route = (r) => json(500, {'error': 'Something went wrong.'}),
      );
      addTearDown(() => finish(tester, w));
      await drain(tester);
    },
    formFactors: const [TestFF.desktop, TestFF.phone],
    textScaleVariant: false,
  );
  goldenMatrix(
    'messages-offline',
    (tester, c) async {
      final w = await pumpPane(tester, ff: c.ff, brightness: c.brightness, resize: false, history: sampleHistory());
      addTearDown(() => finish(tester, w));
      w.blobs.route = (r) => throw const SocketException('offline');
      await tester.runAsync(
        () => w.svc.outbox.send(
          channel,
          'Here is the recording',
          files: [PickedFile(name: 'standup.m4a', type: 'audio/mp4', bytes: Uint8List(10))],
        ),
      );
      // A fixed time for the pending copy, so the picture does not depend on today's clock.
      await tester.runAsync(
        () => (w.s.db.update(
          w.s.db.messages,
        )..where((m) => m.pending.equals(true))).write(MessagesCompanion(createdAt: Value(day + 240000))),
      );
      await drain(tester);
    },
    formFactors: const [TestFF.desktop, TestFF.phone],
    textScaleVariant: false,
  );

  // M7: the message's actions, as a menu (desktop, right click) and a sheet (phone, long press).
  goldenMatrix(
    'M7_actions',
    (tester, c) async {
      await golden(tester, c, history: sampleHistory());
      final row = find.byKey(Key('msg-${sid(day, 2)}'));
      final phone = c.ff == TestFF.phone;
      final at = tester.getTopLeft(row) + Offset(phone ? 320 : 400, phone ? 38 : 20);
      if (phone) {
        await tester.longPressAt(at);
      } else {
        await tester.tapAt(at, buttons: kSecondaryButton);
      }
      await tester.pumpAndSettle();
    },
    formFactors: const [TestFF.desktop, TestFF.phone],
    textScaleVariant: false,
  );

  // M13: the picture viewer's frame (the picture itself still on its way).
  goldenMatrix(
    'M13_viewer',
    (tester, c) async {
      await golden(tester, c, history: sampleHistory());
      final ctx = tester.element(find.byKey(const Key('message-list')));
      unawaited(
        openViewer(ctx, [
          FileRef.fromJson({
            'url': '/uploads/0a1b2c3d.bin',
            'name': 'garden.jpg',
            'type': 'image/jpeg',
            'size': 120000,
            'k': 'AAAA',
            'w': 1200,
            'h': 800,
            'alt': 'Tomatoes ripening on the vine',
          }),
          FileRef.fromJson({
            'url': '/uploads/4e5f6a7b.bin',
            'name': 'shed.jpg',
            'type': 'image/jpeg',
            'size': 90000,
            'k': 'AAAA',
          }),
        ], 0),
      );
      await drain(tester);
    },
    formFactors: const [TestFF.desktop, TestFF.phone],
    textScaleVariant: false,
  );
}

class _ReadLog implements ListsActions {
  final ids = <String>[];
  @override
  Future<void> openDm(String userId) async {}
  @override
  Future<void> markRead(ConversationRef c, String messageId) async => ids.add(messageId);
  final whole = <ConversationRef>[];
  @override
  Future<void> markConversationRead(ConversationRef c) async => whole.add(c);
}
