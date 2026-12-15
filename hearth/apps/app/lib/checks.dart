// Milestone M0 go/no-go checks that run inside the app: the Rust core, the encrypted database (SQLCipher) and WebRTC.
// The hello screen shows their results, and integration_test/app_test.dart runs them on every CI platform.
// docs/NATIVE-M0-GONOGO.md records what they showed.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:sqlite3/sqlite3.dart';

import 'src/rust/api/smoke.dart';

/// The Argon2id smoke test: this password and salt, through the real hearth/public/js/e2ee.js, give [smokeAuthKey]
/// (apps/vectors/out/kdf.json, case "app smoke test"). Not a secret; nobody's account uses it.
const smokePassword = 'cindrly-m0-smoke';
const smokeSaltB64 = 'Y2luZHJseS1tMC1zYWx0IQ==';
const smokeAuthKey = '03d5bd7b41fde6bfd3ca58746970c9137ed0f0cddbd351485378faca1abefdce';

/// "Linux 6.8.0-...", "Windows 10 Pro 10.0 (Build 19045)", "macOS Version 14.5 ..." and so on.
String platformLabel() {
  if (kIsWeb) return 'Web';
  final name = switch (Platform.operatingSystem) {
    'ios' => 'iOS',
    'macos' => 'macOS',
    'android' => 'Android',
    'windows' => 'Windows',
    'linux' => 'Linux',
    final other => other,
  };
  final version = Platform.operatingSystemVersion;
  // Linux reports the kernel ("Linux 6.8.0 ..."), so don't say "Linux" twice.
  return version.startsWith(name) ? version : '$name $version';
}

/// Derives the account keys for the smoke password in Rust and checks they match the web client's.
Future<DerivedKeys> checkRustKdf() async {
  final keys = await deriveAccountKeys(password: smokePassword, saltB64: smokeSaltB64);
  if (keys.authKeyHex != smokeAuthKey) {
    throw StateError('authKey ${keys.authKeyHex} is not the web client\'s $smokeAuthKey');
  }
  return keys;
}

/// Opens an encrypted SQLCipher database in a temporary folder, writes a row, and checks that it can only be read with
/// the key. Returns SQLCipher's version. Fails if the app silently got plain SQLite instead.
Future<String> checkSqlcipher() async {
  final dir = await Directory.systemTemp.createTemp('cindrly-m0-');
  final path = '${dir.path}${Platform.pathSeparator}check.db';
  try {
    var db = sqlite3.open(path);
    final version = db.select('PRAGMA cipher_version');
    if (version.isEmpty || '${version.first.values.first}'.isEmpty) {
      db.close();
      throw StateError('This is plain SQLite, not SQLCipher');
    }
    db.execute("PRAGMA key = 'cindrly-m0-test-key'");
    db.execute('CREATE TABLE t (v TEXT)');
    db.execute("INSERT INTO t VALUES ('hello')");
    db.close();

    // Without the key the file must be unreadable.
    db = sqlite3.open(path);
    var unreadable = false;
    try {
      db.select('SELECT count(*) FROM sqlite_master');
    } on SqliteException {
      unreadable = true;
    }
    db.close();
    if (!unreadable) throw StateError('The database could be read without its key');

    db = sqlite3.open(path);
    db.execute("PRAGMA key = 'cindrly-m0-test-key'");
    final row = db.select('SELECT v FROM t').first;
    db.close();
    if (row['v'] != 'hello') throw StateError('Read back ${row['v']}');
    return 'SQLCipher ${version.first.values.first}';
  } finally {
    await dir.delete(recursive: true);
  }
}

/// Two WebRTC peer connections inside the app call each other (no server, no camera) and send a message over a data
/// channel. Proves libwebrtc loads and works on this platform. Calls against a browser come in milestone M6.
/// [log] hears each step, so a check that hangs or takes the app down shows how far it got.
Future<String> checkWebrtcLoopback({
  Duration timeout = const Duration(seconds: 30),
  void Function(String step)? log,
}) async {
  void step(String s) => log?.call(s);
  final config = <String, dynamic>{'iceServers': <dynamic>[]};
  step('creating peer connection a');
  final a = await createPeerConnection(config);
  step('creating peer connection b');
  final b = await createPeerConnection(config);
  // Candidates can arrive before the other side has its remote description; adding one then fails ("The remote
  // description was null"). Hold them until it is set. After close, late candidates are dropped.
  var closed = false;
  final toA = <RTCIceCandidate>[], toB = <RTCIceCandidate>[];
  var aReady = false, bReady = false;
  Future<void> add(RTCPeerConnection pc, RTCIceCandidate c) async {
    if (closed) return;
    try {
      await pc.addCandidate(c);
    } catch (e) {
      if (!closed) step('addCandidate failed: $e');
    }
  }

  try {
    a.onIceCandidate = (c) => bReady ? add(b, c) : toB.add(c);
    b.onIceCandidate = (c) => aReady ? add(a, c) : toA.add(c);
    a.onIceConnectionState = (state) => step('a: $state');
    b.onIceConnectionState = (state) => step('b: $state');
    final got = Completer<String>();
    b.onDataChannel = (channel) {
      channel.onMessage = (m) {
        if (!got.isCompleted) got.complete(m.text);
      };
    };
    step('creating the data channel');
    final channel = await a.createDataChannel('m0', RTCDataChannelInit());
    final open = Completer<void>();
    channel.onDataChannelState = (state) {
      if (state == RTCDataChannelState.RTCDataChannelOpen && !open.isCompleted) open.complete();
    };
    step('offer and answer');
    final offer = await a.createOffer();
    await a.setLocalDescription(offer);
    await b.setRemoteDescription(offer);
    bReady = true;
    for (final c in toB) {
      await add(b, c);
    }
    toB.clear();
    final answer = await b.createAnswer();
    await b.setLocalDescription(answer);
    await a.setRemoteDescription(answer);
    aReady = true;
    for (final c in toA) {
      await add(a, c);
    }
    toA.clear();
    step('waiting for the data channel to open');
    await open.future.timeout(timeout);
    step('sending a message');
    await channel.send(RTCDataChannelMessage('hello from the other peer'));
    final text = await got.future.timeout(timeout);
    step('message received');
    if (text != 'hello from the other peer') throw StateError('Got "$text"');
    return 'peer connection and data channel work';
  } finally {
    step('closing');
    closed = true;
    await a.close();
    await b.close();
  }
}

/// The screen-share path on desktop: lists the screens WebRTC could capture (Windows Graphics Capture, ScreenCaptureKit
/// on macOS, X11 or PipeWire on Linux). Nothing is captured. macOS asks for screen-recording permission first, so the
/// tests only call this on Windows and Linux.
Future<int> countShareableScreens() async {
  final sources = await desktopCapturer.getSources(types: [SourceType.Screen]);
  return sources.length;
}

bool get isDesktop => !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
