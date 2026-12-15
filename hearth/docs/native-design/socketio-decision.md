# Socket.IO client for the native app: decision (M3)

**Decision: the app uses its own Socket.IO v4 client** (`apps/app/lib/core/realtime/`, about 400 lines over
dart:io's `WebSocket`), not the `socket_io_client` package. The Rust test bot has its own small client too
(`apps/core/crates/cindrly-bot/src/sio.rs`). Both speak only the WebSocket transport and follow the web client's
reconnect and sign-out rules (`public/js/conn.js`).

## What the server speaks

`hearth/server/index.js` runs socket.io **4.8.4** (engine.io 6.6.13, socket.io-parser 4.2.7). That is Engine.IO
protocol 4 and Socket.IO protocol 5, with `pingInterval` 10 s, `pingTimeout` 8 s and `maxHttpBufferSize` 256 KiB. The
session token goes in the handshake's `auth.token`. The connection middleware refuses with `unauthorized`,
`maintenance`, `too_many_connections` or `rate_limited`. The server says `session:revoked {reason}` before it drops a
session's sockets, and `flood` before it drops a socket that sent too much. A client may open the WebSocket transport
directly (`/socket.io/?EIO=4&transport=websocket`), with no long-polling first.

## How the two were compared

`apps/tools/sio-probe` runs the same checks against a socket.io server set up like Cindrly's: the same
`node_modules`, ping settings, buffer limit and `auth.token` middleware. The candidates were `socket_io_client`
3.1.6 (the current release, with `forceNew` and WebSocket transport) and our client.

```sh
cd hearth/apps/tools/sio-probe && node server.mjs 47917 & dart run bin/probe.dart http://127.0.0.1:47917
```

| Check | socket_io_client 3.1.6 | own client |
|---|---|---|
| Correct against socket.io 4.8.4: handshake, ping/pong, events | yes | yes |
| Auth handshake: `auth.token`; refusal message (`unauthorized`) reported | yes / yes | yes / yes |
| Binary attachments, server to client | yes (ByteBuffer / List) | yes (Uint8List) |
| Binary attachments, client to server, with an ack | yes | yes |
| Extra headers on the WebSocket (X-Forwarded-For) | yes | yes |
| Reconnects after the transport closes | yes | yes (backoff 1 s doubling to 5 s, ±50 %) |
| After `io server disconnect` (the server dropped us; flood, session moves) | stays down: the app must reconnect | reconnects after 2 s, or 10 s after `flood` (conn.js) |
| New token on the next handshake (token rotation) | yes, by mutating `socket.auth` before `connect()` | yes, read from the token source at every connect |
| `session:revoked` → sign out, `token_rotated` → wait for the new token, `unauthorized` → sign out unless a new token comes within 15 s | app code around it | built in, unit-tested (`test/core/realtime_test.dart`) |
| Uncaught errors | **yes**: when the server drops the socket, `WebSocketConnectionClosed` is thrown from its own close path as an uncaught async error, which kills a plain Dart isolate (the probe has to run it in `runZonedGuarded`) | none |
| Pitfall: managers are cached per URL | a socket made after a refused one reuses the refused manager unless `forceNew` is set | n/a |
| TLS pinning hook | `webSocketConnector` option | `ioConnector(client: HttpClient)` (same HttpClient as REST) |
| Dependencies | socket_io_client, socket_io_common, web_socket, web, logging | none (dart:io) |
| Testable without a server | no injection point for timers | connector, sleep, random and token wait are injected; 18 tests run in about 1 s |

## Why our own client

1. **Correctness on the path that matters most.** Cindrly's server drops sockets on purpose: `flood`, session moves,
   revoked sessions. On exactly that path the package throws an uncaught error from its own code. In an app that is a
   crash, or at best a zone-level error handler that hides other problems.
2. **The rules are the product, not the transport.** What signs a device out, what waits for a rotated token, and how
   long to back off are conn.js's rules. With the package they would sit in callbacks around a state machine that has
   its own ideas: it does not reconnect after a server disconnect, it caches managers, and its backoff and reconnect
   counters are internal. In our client they are one function per rule (`rules.dart`) that the socket calls and the
   tests call. The Rust bot has the same functions (`sio.rs` `rules`).
3. **Small and fully testable.** The protocol subset Cindrly needs is small (`packet.dart`): WebSocket only, one
   namespace, events, acks, binary attachments. Everything time-related is injectable, so token expiry, re-auth,
   revocation, flood and rate-limit backoff are unit-tested deterministically against a fake server. The real server
   is exercised by `apps/tools/interop` in CI.
4. **No extra supply chain** for the component that carries every message. The package pulls in four packages, and
   their releases would have to be tracked against the server's socket.io version.

What we give up: long-polling fallback (not needed, since every platform the app targets has WebSockets and the
server accepts them directly), other namespaces, and the package's maintenance. The wire format is pinned by
`test/core/realtime_test.dart`, and by the interop job against the real server on every change to `hearth/server`.
If socket.io changes protocol (a v5), the interop job fails first.

## Revisit if

- the server starts using namespaces, rooms on the client side, or long-polling-only deployments; or
- `socket_io_client` fixes the uncaught error, and the app needs something it does that ours does not.
