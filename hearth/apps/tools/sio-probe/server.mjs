// A Socket.IO server set up like hearth/server/index.js (the same socket.io package from hearth/node_modules, the
// same ping settings and buffer limit, the token in handshake.auth), for comparing Dart Socket.IO clients
// (bin/probe.dart). Prints its port on stdout.
//   node server.mjs [port]
import { createRequire } from 'node:module';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(path.join(here, '../../../package.json'));
const { Server } = require('socket.io');

const port = Number(process.argv[2] || 47917);
const server = http.createServer();
const io = new Server(server, { pingInterval: 10000, pingTimeout: 8000, maxHttpBufferSize: 256 * 1024 });
// Any token starting with "good" works until it is rotated away.
const revoked = new Set();
const seen = [];
io.use((socket, next) => {
  const t = socket.handshake.auth && socket.handshake.auth.token;
  seen.push({ token: t, xff: socket.handshake.headers['x-forwarded-for'] || null, transport: socket.conn.transport.name });
  if (typeof t !== 'string' || !t.startsWith('good') || revoked.has(t)) return next(new Error('unauthorized'));
  next();
});
io.on('connection', (socket) => {
  socket.emit('hello', { bin: Buffer.from([1, 2, 3, 255]), text: 'hi' });
  socket.on('echo', (data, cb) => { if (typeof cb === 'function') cb(data); });
  socket.on('kick', () => socket.disconnect(true)); // 'io server disconnect'
  socket.on('drop', () => socket.conn.close()); // transport close
  socket.on('rotate', () => { revoked.add(socket.handshake.auth.token); socket.emit('session:revoked', { reason: 'token_rotated' }); socket.disconnect(true); });
  socket.on('seen', (cb) => cb(seen));
});
server.listen(port, '127.0.0.1', () => console.log(port));
