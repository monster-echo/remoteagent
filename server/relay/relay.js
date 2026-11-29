'use strict';

/**
 * RemoteAgent relay v2.
 *
 * One persistent WebSocket per side (controller = phone, agent = DSH plugin).
 * The relay verifies short-lived per-device tokens, pairs phones with PCs through
 * a one-time code, and forwards opaque frames. Task prompts, file paths, and
 * model output are end-to-end encrypted by the two peers; this process never
 * parses or stores them.
 *
 * Required env:
 *   RELAY_SECRET  HMAC key for device tokens (server only)
 * Optional:
 *   PORT          default 8787
 *   PUBLIC_URL    default https://ali.rwecho.top (used in pairing URLs)
 *   MAX_FRAME     default 1048576
 *   TOKEN_TTL     seconds, default 30 days
 *   PAIR_TTL      seconds, default 600
 */

const http = require('node:http');
const crypto = require('node:crypto');

const PORT = Number(process.env.PORT || 8787);
const MAX_FRAME = Number(process.env.MAX_FRAME || 1024 * 1024);
const SECRET = process.env.RELAY_SECRET || '';
const PUBLIC_URL = (process.env.PUBLIC_URL || 'https://ali.rwecho.top').replace(/\/+$/, '');
const TOKEN_TTL = Number(process.env.TOKEN_TTL || 30 * 24 * 3600);
const PAIR_TTL = Number(process.env.PAIR_TTL || 600);
const PAIR_ATTEMPTS = 6;
const GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
const WS_PROTOCOL = 'remoteagent.v2';
const STARTED_AT = Date.now();

/** @type {Map<string, Device>} */
const devices = new Map();
/** @type {Map<string, Connection>} */
const connections = new Map();
const pairRate = new Map();
let connectionSeq = 0;

function now() { return Date.now(); }
function b64url(buf) { return Buffer.from(buf).toString('base64url'); }
function randomId(prefix) { return `${prefix}${crypto.randomBytes(12).toString('hex')}`; }
function safeEqual(a, b) {
  const ba = Buffer.from(String(a || ''));
  const bb = Buffer.from(String(b || ''));
  return ba.length === bb.length && crypto.timingSafeEqual(ba, bb);
}
function normalizePairCode(input) { return String(input || '').replace(/\D/g, '').slice(0, 6); }
function newPairCode() { return String(crypto.randomInt(100000, 1000000)); }

function signToken(deviceId, role, epoch) {
  const header = b64url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payload = b64url(JSON.stringify({
    v: 2,
    sub: deviceId,
    role,
    epoch,
    iat: Math.floor(now() / 1000),
    exp: Math.floor(now() / 1000) + TOKEN_TTL,
    jti: crypto.randomBytes(8).toString('hex'),
  }));
  const data = `${header}.${payload}`;
  const sig = b64url(crypto.createHmac('sha256', SECRET).update(data).digest());
  return `${data}.${sig}`;
}

function verifyToken(token, expectedRole) {
  if (typeof token !== 'string' || token.length < 32 || token.length > 4096) return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  const data = `${parts[0]}.${parts[1]}`;
  const expected = b64url(crypto.createHmac('sha256', SECRET).update(data).digest());
  if (!safeEqual(expected, parts[2])) return null;
  let payload;
  try {
    payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
  } catch (_) {
    return null;
  }
  if (!payload || payload.v !== 2 || typeof payload.sub !== 'string') return null;
  if (payload.role !== expectedRole) return null;
  if (!Number.isFinite(payload.exp) || payload.exp <= Math.floor(now() / 1000)) return null;
  const device = devices.get(payload.sub);
  if (device && Number(payload.epoch) !== device.epoch) return null;
  return payload;
}

function deviceFor(payload) {
  let device = devices.get(payload.sub);
  if (!device) {
    // Tokens survive a relay restart. Recreate the room record from the signed
    // token; pairing codes are intentionally ephemeral.
    device = {
      id: payload.sub,
      name: '',
      platform: 'unknown',
      epoch: Number(payload.epoch) || 0,
      createdAt: now(),
      pairCode: '',
      pairExpires: 0,
      attempts: 0,
      lastPairAt: 0,
    };
    devices.set(device.id, device);
  }
  return device;
}

function publicDevice(device) {
  return {
    deviceId: device.id,
    deviceName: device.name || '我的电脑',
    platform: device.platform,
    online: !!(connections.get(device.id) && connections.get(device.id).agent),
    pairExpiresAt: device.pairExpires,
  };
}

function pairUrl(device, code) {
  const ws = PUBLIC_URL.replace(/^http/, 'ws') + '/agent/v1';
  const params = new URLSearchParams({
    v: '2',
    relay: ws,
    deviceId: device.id,
    code,
    name: device.name || '我的电脑',
    platform: device.platform,
  });
  return `remoteagent://pair?${params.toString()}`;
}

function httpJson(res, status, body) {
  const text = JSON.stringify(body);
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
    'content-length': Buffer.byteLength(text),
  });
  res.end(text);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > 8192) { reject(new Error('body too large')); req.destroy(); return; }
      chunks.push(chunk);
    });
    req.on('end', () => {
      try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}')); }
      catch (_) { reject(new Error('invalid json')); }
    });
    req.on('error', reject);
  });
}

function rateLimited(ip) {
  const nowMs = now();
  const list = (pairRate.get(ip) || []).filter((ts) => nowMs - ts < 60_000);
  if (list.length >= 20) return true;
  list.push(nowMs);
  pairRate.set(ip, list);
  return false;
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

function send(conn, opcode, payload) {
  if (!conn || conn.closed || conn.socket.destroyed) return;
  try {
    conn.socket.write(frame(opcode, payload));
    conn.lastWrite = now();
  } catch (_) { /* closed */ }
}

function sendJson(conn, value) {
  send(conn, 0x1, Buffer.from(JSON.stringify(value)));
}

function close(conn, code, reason) {
  if (!conn || conn.closed) return;
  const body = Buffer.alloc(2 + Buffer.byteLength(reason || ''));
  body.writeUInt16BE(code || 1000, 0);
  body.write(reason || '', 2);
  // Write the close frame before marking closed; send() refuses closed peers.
  if (!conn.socket.destroyed) {
    try { conn.socket.write(frame(0x8, body)); } catch (_) {}
  }
  conn.closed = true;
  setTimeout(() => { try { conn.socket.destroy(); } catch (_) {} }, 100);
}

function decode(conn, chunk) {
  conn.buffer = Buffer.concat([conn.buffer, chunk]);
  if (conn.buffer.length > MAX_FRAME * 4) { close(conn, 1009, 'too large'); return; }
  while (conn.buffer.length >= 2) {
    const b0 = conn.buffer[0];
    const b1 = conn.buffer[1];
    const fin = (b0 & 0x80) !== 0;
    const opcode = b0 & 0x0f;
    const masked = (b1 & 0x80) !== 0;
    let len = b1 & 0x7f;
    let offset = 2;
    if (len === 126) {
      if (conn.buffer.length < 4) return;
      len = conn.buffer.readUInt16BE(2);
      offset = 4;
    } else if (len === 127) {
      if (conn.buffer.length < 10) return;
      const big = conn.buffer.readBigUInt64BE(2);
      if (big > BigInt(MAX_FRAME)) { close(conn, 1009, 'too large'); return; }
      len = Number(big);
      offset = 10;
    }
    if (len > MAX_FRAME) { close(conn, 1009, 'too large'); return; }
    if (!masked) { close(conn, 1002, 'mask required'); return; }
    if (conn.buffer.length < offset + 4 + len) return;
    const mask = conn.buffer.subarray(offset, offset + 4);
    offset += 4;
    const payload = Buffer.from(conn.buffer.subarray(offset, offset + len));
    conn.buffer = conn.buffer.subarray(offset + len);
    for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3];
    conn.lastSeen = now();

    if (opcode === 0x8) { close(conn, 1000, 'bye'); return; }
    if (opcode === 0x9) { send(conn, 0x0a, payload); continue; }
    if (opcode === 0x0a) continue;

    if (opcode === 0x1 || opcode === 0x2) {
      if (conn.fragOpcode !== -1) { close(conn, 1002, 'bad fragment'); return; }
      if (fin) { forward(conn, opcode, payload); }
      else { conn.fragOpcode = opcode; conn.fragParts = [payload]; conn.fragSize = payload.length; }
      continue;
    }
    if (opcode === 0x0) {
      if (conn.fragOpcode === -1) { close(conn, 1002, 'unexpected continuation'); return; }
      conn.fragSize += payload.length;
      if (conn.fragSize > MAX_FRAME) { close(conn, 1009, 'too large'); return; }
      conn.fragParts.push(payload);
      if (fin) {
        const whole = Buffer.concat(conn.fragParts);
        const op = conn.fragOpcode;
        conn.fragOpcode = -1;
        conn.fragParts = [];
        conn.fragSize = 0;
        forward(conn, op, whole);
      }
      continue;
    }
    close(conn, 1002, 'bad opcode');
    return;
  }
}

function peerOf(conn) {
  const room = connections.get(conn.deviceId);
  if (!room) return null;
  return conn.role === 'controller' ? room.agent : room.controller;
}

function forward(conn, opcode, payload) {
  const peer = peerOf(conn);
  if (!peer || peer.closed) {
    sendJson(conn, { t: 'relay/offline', ts: now() });
    return;
  }
  send(peer, opcode, payload);
}

function leave(conn) {
  if (!conn || conn.closed) return;
  conn.closed = true;
  const room = connections.get(conn.deviceId);
  if (room) {
    if (conn.role === 'controller' && room.controller === conn) room.controller = null;
    if (conn.role === 'agent' && room.agent === conn) room.agent = null;
    if (!room.controller && !room.agent) {
      connections.delete(conn.deviceId);
    } else {
      const peer = peerOf(conn);
      if (peer && !peer.closed) sendJson(peer, { t: 'relay/peer', online: false, role: conn.role, ts: now() });
    }
  }
}

function join(conn) {
  let room = connections.get(conn.deviceId);
  if (!room) {
    room = { controller: null, agent: null };
    connections.set(conn.deviceId, room);
  }
  const previous = room[conn.role];
  room[conn.role] = conn;
  if (previous && previous !== conn && !previous.closed) {
    close(previous, 4001, 'replaced');
  }
  const peer = conn.role === 'controller' ? room.agent : room.controller;
  sendJson(conn, {
    t: 'relay/ready',
    role: conn.role,
    deviceId: conn.deviceId,
    peer: !!peer,
    serverTime: now(),
    relay: PUBLIC_URL,
  });
  if (peer && !peer.closed) {
    sendJson(peer, { t: 'relay/peer', online: true, role: conn.role, ts: now() });
  }
}

function handleUpgrade(req, socket, head) {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  if (url.pathname !== '/agent/v1') {
    socket.write('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
    socket.destroy();
    return;
  }
  const deviceId = url.searchParams.get('deviceId') || '';
  const role = url.searchParams.get('role') || '';
  if (!/^[A-Za-z0-9_-]{1,64}$/.test(deviceId) || (role !== 'controller' && role !== 'agent')) {
    socket.write('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n');
    socket.destroy();
    return;
  }
  const protocols = String(req.headers['sec-websocket-protocol'] || '')
    .split(',').map((s) => s.trim()).filter(Boolean);
  let token = '';
  if (protocols[1] && protocols[1] !== WS_PROTOCOL) token = protocols[1];
  const auth = String(req.headers.authorization || '');
  if (!token && auth.startsWith('Bearer ')) token = auth.slice(7);
  if (!token) {
    console.warn(`ws 401 missing token role=${role}`);
    socket.write('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n');
    socket.destroy();
    return;
  }
  const payload = verifyToken(token, role);
  if (!payload || payload.sub !== deviceId) {
    console.warn(`ws 401 invalid token role=${role} device=${deviceId.slice(0, 12)} payload=${payload ? 'role-mismatch' : 'verify-failed'}`);
    socket.write('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n');
    socket.destroy();
    return;
  }
  const key = req.headers['sec-websocket-key'];
  if (!key) {
    socket.write('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n');
    socket.destroy();
    return;
  }
  const accept = crypto.createHash('sha1').update(key + GUID).digest('base64');
  // Echo a subprotocol only when the client requested one. HarmonyOS's
  // WebSocket stack rejects a handshake that selects an unrequested protocol.
  const protocolLine = protocols.includes(WS_PROTOCOL) ? `Sec-WebSocket-Protocol: ${WS_PROTOCOL}\r\n` : '';
  socket.write(
    'HTTP/1.1 101 Switching Protocols\r\n' +
    'Upgrade: websocket\r\n' +
    'Connection: Upgrade\r\n' +
    `Sec-WebSocket-Accept: ${accept}\r\n` +
    protocolLine + '\r\n',
  );
  socket.setNoDelay(true);
  const device = deviceFor(payload);
  const conn = {
    id: ++connectionSeq,
    socket,
    deviceId,
    role,
    buffer: Buffer.alloc(0),
    fragOpcode: -1,
    fragParts: [],
    fragSize: 0,
    closed: false,
    lastSeen: now(),
    lastWrite: now(),
    device,
  };
  socket.on('data', (chunk) => decode(conn, chunk));
  socket.on('close', () => leave(conn));
  socket.on('error', () => leave(conn));
  join(conn);
  if (head && head.length) decode(conn, head);
}

async function handleHttp(req, res) {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  if (req.method === 'GET' && url.pathname === '/agent/health') {
    httpJson(res, 200, {
      ok: true,
      v: 2,
      rooms: connections.size,
      devices: devices.size,
      uptime: Math.floor((now() - STARTED_AT) / 1000),
      now: now(),
    });
    return;
  }
  if (req.method === 'POST' && url.pathname === '/agent/v1/pair/start') {
    if (rateLimited(req.socket.remoteAddress || 'unknown')) {
      httpJson(res, 429, { error: 'rate_limited', message: '请求过于频繁' });
      return;
    }
    let body;
    try { body = await readBody(req); }
    catch (e) { httpJson(res, 400, { error: 'bad_request', message: e.message }); return; }
    let deviceId = typeof body.deviceId === 'string' ? body.deviceId : '';
    const name = String(body.deviceName || '我的电脑').slice(0, 80);
    const platform = String(body.platform || 'unknown').slice(0, 32);
    if (deviceId && !/^[A-Za-z0-9_-]{1,64}$/.test(deviceId)) {
      httpJson(res, 400, { error: 'bad_device_id', message: 'deviceId 不合法' });
      return;
    }
    let device = deviceId ? devices.get(deviceId) : undefined;
    if (device) {
      const auth = String(req.headers.authorization || '');
      const payload = auth.startsWith('Bearer ') ? verifyToken(auth.slice(7), 'agent') : null;
      if (!payload || payload.sub !== deviceId) {
        httpJson(res, 409, { error: 'device_exists', message: '该电脑已注册，请在电脑端重新生成配对码' });
        return;
      }
      device.epoch = Number(payload.epoch) || device.epoch;
    } else {
      deviceId = randomId('dev_');
      device = {
        id: deviceId,
        name,
        platform,
        epoch: 1,
        createdAt: now(),
        pairCode: '',
        pairExpires: 0,
        attempts: 0,
        lastPairAt: 0,
      };
      devices.set(deviceId, device);
    }
    device.name = name || device.name;
    device.platform = platform || device.platform;
    const code = newPairCode();
    device.pairCode = code;
    device.pairExpires = now() + PAIR_TTL * 1000;
    device.attempts = 0;
    device.lastPairAt = now();
    const agentToken = signToken(device.id, 'agent', device.epoch);
    httpJson(res, 200, {
      ok: true,
      deviceId: device.id,
      deviceName: device.name,
      deviceToken: agentToken,
      pairCode: code,
      pairUrl: pairUrl(device, code),
      expiresAt: device.pairExpires,
      relayUrl: PUBLIC_URL.replace(/^http/, 'ws') + '/agent/v1',
    });
    return;
  }
  if (req.method === 'POST' && url.pathname === '/agent/v1/pair/complete') {
    if (rateLimited(req.socket.remoteAddress || 'unknown')) {
      httpJson(res, 429, { error: 'rate_limited', message: '请求过于频繁' });
      return;
    }
    let body;
    try { body = await readBody(req); }
    catch (e) { httpJson(res, 400, { error: 'bad_request', message: e.message }); return; }
    const deviceId = String(body.deviceId || '');
    const code = normalizePairCode(body.code);
    const device = devices.get(deviceId);
    if (!device || !device.pairCode || device.pairExpires < now()) {
      httpJson(res, 401, { error: 'pair_expired', message: '配对码已过期，请在电脑端重新生成' });
      return;
    }
    if (device.attempts >= PAIR_ATTEMPTS) {
      device.pairCode = '';
      httpJson(res, 401, { error: 'pair_locked', message: '尝试次数过多，请在电脑端重新生成配对码' });
      return;
    }
    device.attempts += 1;
    if (!safeEqual(device.pairCode, code)) {
      httpJson(res, 401, { error: 'pair_invalid', message: '配对码不正确' });
      return;
    }
    const controllerToken = signToken(device.id, 'controller', device.epoch);
    device.pairCode = '';
    device.pairExpires = 0;
    device.attempts = 0;
    httpJson(res, 200, {
      ok: true,
      deviceId: device.id,
      deviceName: device.name || '我的电脑',
      platform: device.platform,
      deviceToken: controllerToken,
      relayUrl: PUBLIC_URL.replace(/^http/, 'ws') + '/agent/v1',
    });
    return;
  }
  if (req.method === 'POST' && url.pathname === '/agent/v1/pair/revoke') {
    const auth = String(req.headers.authorization || '');
    const payload = auth.startsWith('Bearer ') ? verifyToken(auth.slice(7), 'agent') : null;
    if (!payload) { httpJson(res, 401, { error: 'unauthorized' }); return; }
    const device = devices.get(payload.sub);
    if (!device) { httpJson(res, 404, { error: 'not_found' }); return; }
    device.epoch += 1;
    device.pairCode = '';
    device.pairExpires = 0;
    const room = connections.get(device.id);
    if (room && room.controller && !room.controller.closed) close(room.controller, 4003, 'revoked');
    const agentToken = signToken(device.id, 'agent', device.epoch);
    httpJson(res, 200, { ok: true, deviceToken: agentToken, epoch: device.epoch });
    return;
  }
  if (req.method === 'GET' && url.pathname === '/agent/v1/pair/status') {
    const deviceId = url.searchParams.get('deviceId') || '';
    const device = devices.get(deviceId);
    if (!device) { httpJson(res, 404, { error: 'not_found' }); return; }
    httpJson(res, 200, { ok: true, ...publicDevice(device), pairExpiresAt: device.pairExpires });
    return;
  }
  httpJson(res, 404, { error: 'not_found' });
}

if (!SECRET || SECRET.length < 24) {
  console.error('RELAY_SECRET must be set and at least 24 characters');
  process.exit(1);
}

const server = http.createServer((req, res) => {
  handleHttp(req, res).catch((e) => {
    try { httpJson(res, 500, { error: 'internal', message: e.message }); } catch (_) {}
  });
});
server.on('upgrade', (req, socket, head) => {
  try { handleUpgrade(req, socket, head); }
  catch (error) {
    console.error(`upgrade error: ${error && error.stack ? error.stack : error}`);
    try { socket.destroy(); } catch (_) {}
  }
});
server.on('clientError', (_err, socket) => { try { socket.destroy(); } catch (_) {} });
server.listen(PORT, '0.0.0.0', () => {
  console.log(`RemoteAgent relay v2 listening on :${PORT} (${PUBLIC_URL})`);
});

setInterval(() => {
  const cutoff = now() - 75_000;
  for (const conn of [...connections.values()].flatMap((room) => [room.controller, room.agent])) {
    if (!conn) continue;
    if (conn.lastSeen < cutoff || conn.socket.destroyed) {
      close(conn, 1011, 'timeout');
      leave(conn);
      continue;
    }
    send(conn, 0x9, Buffer.alloc(0));
  }
}, 25_000).unref();

function shutdown(signal) {
  console.log(`relay shutting down (${signal})`);
  for (const room of connections.values()) {
    for (const conn of [room.controller, room.agent]) {
      if (conn) close(conn, 1001, 'server shutdown');
    }
  }
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 3000).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
