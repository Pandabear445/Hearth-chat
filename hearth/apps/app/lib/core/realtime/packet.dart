// Socket.IO v4 packets (protocol 5) inside Engine.IO v4 messages, as the server's socket.io 4.8 / engine.io 6.6 speak
// them over a WebSocket. The same format as apps/core/crates/cindrly-bot/src/sio.rs (the Rust test client).
//
//   engine.io  0{json} open (sid, pingInterval, pingTimeout), 1 close, 2 ping (server -> client), 3 pong, 4 message,
//              6 noop; binary attachments are WebSocket binary frames, sent right after the packet that counts them
//   socket.io  0 CONNECT {auth}, 1 DISCONNECT, 2 EVENT [name, ...args], 3 ACK [...], 4 CONNECT_ERROR {message},
//              5 BINARY_EVENT, 6 BINARY_ACK; binary packets start "<n>-"; an ack id is the number after that
import 'dart:convert';
import 'dart:typed_data';

class SioType {
  static const connect = 0;
  static const disconnect = 1;
  static const event = 2;
  static const ack = 3;
  static const connectError = 4;
  static const binaryEvent = 5;
  static const binaryAck = 6;
}

class SioPacket {
  SioPacket(this.type, this.data, {this.id, this.attachments = 0});
  final int type;
  final Object? data;
  final int? id;
  final int attachments;

  @override
  String toString() => 'SioPacket($type, id: $id, attachments: $attachments, $data)';
}

/// An encoded packet: the text frame (with the engine.io "4" in front) and the binary frames that follow it.
class Encoded {
  Encoded(this.text, this.binaries);
  final String text;
  final List<Uint8List> binaries;
}

/// Encodes a socket.io packet. Uint8List values anywhere in [data] go out as binary attachments.
Encoded encodePacket(int type, Object? data, {int? id}) {
  final bins = <Uint8List>[];
  final d = _takeBinaries(data, bins);
  var t = type;
  if (bins.isNotEmpty && type == SioType.event) t = SioType.binaryEvent;
  if (bins.isNotEmpty && type == SioType.ack) t = SioType.binaryAck;
  final b = StringBuffer('4$t');
  if (bins.isNotEmpty) b.write('${bins.length}-');
  if (id != null) b.write(id);
  if (d != null) b.write(jsonEncode(d));
  return Encoded(b.toString(), bins);
}

Object? _takeBinaries(Object? v, List<Uint8List> bins) {
  if (v is Uint8List) {
    bins.add(v);
    return {'_placeholder': true, 'num': bins.length - 1};
  }
  if (v is Map) return v.map((k, x) => MapEntry(k, _takeBinaries(x, bins)));
  if (v is List) return v.map((x) => _takeBinaries(x, bins)).toList();
  return v;
}

/// Puts the binary frames that followed a packet back where its placeholders are.
Object? putBinaries(Object? v, List<Uint8List> bins) {
  if (v is Map) {
    if (v['_placeholder'] == true && v['num'] is int) {
      final n = v['num'] as int;
      return n >= 0 && n < bins.length ? bins[n] : null;
    }
    return v.map((k, x) => MapEntry(k, putBinaries(x, bins)));
  }
  if (v is List) return v.map((x) => putBinaries(x, bins)).toList();
  return v;
}

/// Decodes the socket.io part of an engine.io message (the text after the "4"). Null if it is malformed.
SioPacket? decodePacket(String s) {
  if (s.isEmpty) return null;
  final type = s.codeUnitAt(0) - 0x30;
  if (type < 0 || type > 6) return null;
  var i = 1;
  var attachments = 0;
  if (type == SioType.binaryEvent || type == SioType.binaryAck) {
    final dash = s.indexOf('-', 1);
    if (dash < 0) return null;
    attachments = int.tryParse(s.substring(1, dash)) ?? -1;
    if (attachments < 0) return null;
    i = dash + 1;
  }
  // A namespace other than "/" starts with '/' and ends at ','.
  if (i < s.length && s[i] == '/') {
    final comma = s.indexOf(',', i);
    if (comma < 0) return null;
    i = comma + 1;
  }
  final start = i;
  while (i < s.length && s.codeUnitAt(i) >= 0x30 && s.codeUnitAt(i) <= 0x39) {
    i++;
  }
  final id = i > start ? int.tryParse(s.substring(start, i)) : null;
  Object? data;
  if (i < s.length) {
    try {
      data = jsonDecode(s.substring(i));
    } catch (_) {
      return null;
    }
  }
  return SioPacket(type, data, id: id, attachments: attachments);
}
