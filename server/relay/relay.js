'use strict';

/**
 * RemoteAgent WSS relay (MVP).
 *
 * Caddy terminates TLS and forwards /agent/* here. This process only pairs one
 * controller and one agent per deviceId and forwards opaque WebSocket frames.
 * It never parses task content, writes payloads to disk, or logs frame bodies.
 *
 * Required env:
 *   RELAY_SECRET  shared secret required as ?token=...
 * Optional:
 *   PORT          default 8787
 *   MAX_FRAME     default 1048576
 */

const http = require('node:http');
const crypto = require('node:crypto');

const PORT = Number(process.env.PORT || 8787);
const MAX_FRAME = Number(process.env.MAX_FRAME || 1024 * 1024);
const SECRET = process.env.RELAY_SECRET || '';
const GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
const rooms = new Map();
let connectionSeq = 0;

function now() { return Date.now(); }

function safeEqual(a, b) {
  const ba = Buffer.from(String(a || ''));
  const bb = Buffer.from(String(b || ''));
  return ba.length === bb.length && crypto.timingSafeEqual(ba, bb);
}

function httpError(socket, status, text) {
  socket.write(`HTTP/1.1 ${status} ${text}\r\nConnection: close\r\nContent-Type: text/plain\r\nContent-Length: ${Buffer.byteLength(text)}\r\n\r\n${text}`);
  socket.destroy();
}

function frame(opcode, payload) {
  const len = payload.length;
  let header;
  if (len < 126) {
    header = Buffer.alloc(2);
    header[1] = len;
  } else if (len < 65536) {
    header = Buffer.alloc(4);
    header[1] = 126;
    header.writeUInt16BE(len, 2);
  } else {
    header = Buffer.alloc(10);
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(len), 2);
  }
  header[0] = 0x80 | opcode;
  return Buffer.concat([header, payload]);
}

function send(ws, opcode, payload) {
  if (ws.socket.destroyed) return;
  try { ws.socket.write(frame(opcode, payload)); } catch (_) { /* closed */ }
}

function close(ws, code, reason) {
  if (ws.closed) return;
  ws.closed = true;
  const body = Buffer.alloc(2 + Buffer.byteLength(reason || ''));
  body.writeUInt16BE(code || 1000, 0);
  body.write(reason || '', 2);
  send(ws, 0x8, body);
  setTimeout(() => { try { ws.socket.destroy(); } catch (_) {} }, 100);
}

function decode(ws, chunk) {
  ws.buffer = Buffer.concat([ws.buffer, chunk]);
  while (ws.buffer.length >= 2) {
    const b0 = ws.buffer[0];
    const b1 = ws.buffer[1];
    const fin = (b0 & 0x80) !== 0;
    const opcode = b0 & 0x0f;
    const masked = (b1 & 0x80) !== 0;
    let len = b1 & 0x7f;
    let offset = 2;
    if (len === 126) {
      if (ws.buffer.length < 4) return;
      len = ws.buffer.readUInt16BE(2);
      offset = 4;
    } else if (len === 127) {
      if (ws.buffer.length < 10) return;
      const big = ws.buffer.readBigUInt64BE(2);
      if (big > BigInt(MAX_FRAME)) { close(ws, 1009, 'too large'); return; }
      len = Number(big);
      offset = 10;
    }
    if (len > MAX_FRAME) { close(ws, 1009, 'too large'); return; }
    if (!masked) { close(ws, 1002, 'mask required'); return; }
    if (ws.buffer.length < offset + 4 + len) return;
    const mask = ws.buffer.subarray(offset, offset + 4);
    offset += 4;
    const payload = Buffer.from(ws.buffer.subarray(offset, offset + len));
    ws.buffer = ws.buffer.subarray(offset + len);
    for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3];
    ws.lastSeen = now();

    if (opcode === 0x8) { close(ws, 1000, 'bye'); return; }
    if (opcode === 0x9) { send(ws, 0x0a, payload); continue; }
    if (opcode === 0x0a) { continue; }

    if (opcode === 0x1 || opcode === 0x2) {
      if (ws.fragOpcode !== -1) { close(ws, 1002, 'bad fragment'); return; }
      if (fin) { forward(ws, opcode, payload); }
      else { ws.fragOpcode = opcode; ws.fragParts = [payload]; ws.fragSize = payload.length; }
      continue;
    }
    if (opcode === 0x0) {
      if (ws.fragOpcode === -1) { close(ws, 1002, 'unexpected continuation'); return; }
      ws.fragSize += payload.length;
      if (ws.fragSize > MAX_FRAME) { close(ws, 1009, 'too large'); return; }
      ws.fragParts.push(payload);
      if (fin) {
        const whole = Buffer.concat(ws.fragParts);
        const op = ws.fragOpcode;
        ws.fragOpcode = -1; ws.fragParts = []; ws.fragSize = 0;
        forward(ws, op, whole);
      }
      continue;
    }
    close(ws, 1002, 'bad opcode');
    return;
  }
}

function forward(ws, opcode, payload) {
  const peer = ws.peer;
  if (!peer || peer.closed) return;
  send(peer, opcode, payload);
}

function leave(ws) {
  const room = rooms.get(ws.deviceId);
  if (room) {
    if (room.controller === ws) room.controller = null;
    if (room.agent === ws) room.agent = null;
    if (!room.controller && !room.agent) rooms.delete(ws.deviceId);
    else if (ws.peer) {
      const other = ws.peer;
      ws.peer = null;
      other.peer = null;
      if (!other.closed) { other.peer = null; close(other, 1012, 'peer left'); }
    }
  }
  ws.closed = true;
}

function join(ws) {
  let room = rooms.get(ws.deviceId);
  if (!room) {
    room = { controller: null, agent: null };
    rooms.set(ws.deviceId, room);
  }
  const slot = ws.role === 'controller' ? 'controller' : 'agent';
  const old = room[slot];
  if (old && old !== ws) { old.peer = null; close(old, 1012, 'replaced'); }
  room[slot] = ws;
  const peer = slot === 'controller' ? room.agent : room.controller;
  ws.peer = peer || null;
  if (peer && !peer.closed) peer.peer = ws;
}

const server = http.createServer((req, res) => {
  const path = (req.url || '').split('?')[0];
  if (req.method === 'GET' && (path === '/health' || path === '/agent/health')) {
    const body = JSON.stringify({ ok: true, rooms: rooms.size, now: now() });
    res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' });
    res.end(body);
    return;
  }
  res.writeHead(404, { 'content-type': 'text/plain' });
  res.end('not found');
});

server.on('upgrade', (req, socket) => {
  if (!SECRET) { httpError(socket, 503, 'relay secret not configured'); return; }
  let url;
  try { url = new URL(req.url, 'http://relay.local'); } catch (_) { httpError(socket, 400, 'bad url'); return; }
  if (url.pathname !== '/agent/v1') { httpError(socket, 404, 'not found'); return; }
  const deviceId = url.searchParams.get('deviceId') || '';
  const role = url.searchParams.get('role') || '';
  const auth = req.headers['authorization'] || '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7) : (url.searchParams.get('token') || '');
  if (!/^[A-Za-z0-9_-]{1,64}$/.test(deviceId) || (role !== 'controller' && role !== 'agent') || !safeEqual(token, SECRET)) {
    httpError(socket, 401, 'unauthorized');
    return;
  }
  const key = req.headers['sec-websocket-key'];
  if (!key) { httpError(socket, 400, 'missing key'); return; }
  const accept = crypto.createHash('sha1').update(key + GUID).digest('base64');
  socket.write(
    'HTTP/1.1 101 Switching Protocols\r\n' +
    'Upgrade: websocket\r\n' +
    'Connection: Upgrade\r\n' +
    `Sec-WebSocket-Accept: ${accept}\r\n\r\n`
  );
  socket.setNoDelay(true);
  const ws = {
    id: ++connectionSeq, socket, deviceId, role, peer: null, buffer: Buffer.alloc(0),
    fragOpcode: -1, fragParts: [], fragSize: 0, lastSeen: now(), closed: false
  };
  socket.on('data', (chunk) => decode(ws, chunk));
  socket.on('error', () => leave(ws));
  socket.on('close', () => leave(ws));
  join(ws);
  send(ws, 0x1, Buffer.from(JSON.stringify({ type: 'ready', role, deviceId })));
  console.log(`[relay] #${ws.id} ${role} ${deviceId.slice(0, 6)}*** paired=${!!ws.peer}`);
});

const heartbeat = setInterval(() => {
  for (const room of rooms.values()) {
    for (const ws of [room.controller, room.agent]) {
      if (!ws || ws.closed) continue;
      if (now() - ws.lastSeen > 90000) { close(ws, 1001, 'idle'); continue; }
      send(ws, 0x9, Buffer.alloc(0));
    }
  }
}, 30000);
heartbeat.unref();

server.listen(PORT, '0.0.0.0', () => {
  console.log(`[relay] listening on :${PORT}`);
});

process.on('SIGTERM', () => {
  for (const room of rooms.values()) {
    if (room.controller) close(room.controller, 1001, 'shutdown');
    if (room.agent) close(room.agent, 1001, 'shutdown');
  }
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 2000).unref();
});
