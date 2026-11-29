#!/usr/bin/env python3
"""End-to-end relay smoke test: pair, WebSocket auth, bidirectional frames."""
import base64
import json
import os
import socket
import ssl
import struct
import subprocess
import sys
import time
import urllib.request
from urllib.parse import urlparse

ROOT = os.path.dirname(os.path.abspath(__file__))
NODE = os.environ.get('NODE', '/Applications/DevEco-Studio.app/Contents/tools/node/bin/node')
URL = os.environ.get('RELAY_URL', '').rstrip('/')
SECRET = os.environ.get('RELAY_SECRET', '0123456789abcdef0123456789abcdef')
PORT = int(os.environ.get('PORT', '8899'))
proc = None


def http_json(path, body=None, token=None, method=None):
    url = (URL or f'http://127.0.0.1:{PORT}') + path
    headers = {'content-type': 'application/json'}
    if token:
        headers['authorization'] = 'Bearer ' + token
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, headers=headers, method=method or ('POST' if data else 'GET'))
    with urllib.request.urlopen(req, timeout=10) as res:
        return json.load(res)


def wait_ready():
    for _ in range(50):
        try:
            data = http_json('/agent/health')
            if data.get('ok'):
                return
        except Exception:
            pass
        time.sleep(0.1)
    raise RuntimeError('relay did not become ready')


def connect(device_id, role, token):
    target = urlparse(URL or f'http://127.0.0.1:{PORT}')
    secure = target.scheme in ('https', 'wss')
    host = target.hostname or '127.0.0.1'
    port = target.port or (443 if secure else 80)
    raw = socket.create_connection((host, port), timeout=8)
    if secure:
        raw = ssl.create_default_context().wrap_socket(raw, server_hostname=host)
    path = target.path or '/agent/v1'
    if not path.endswith('/agent/v1'):
        path = '/agent/v1'
    key = base64.b64encode(os.urandom(16)).decode()
    req = (f'GET {path}?deviceId={device_id}&role={role}&v=2 HTTP/1.1\r\n'
           f'Host: {host}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
           f'Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n'
           f'Authorization: Bearer {token}\r\n\r\n').encode()
    raw.sendall(req)
    data = b''
    while b'\r\n\r\n' not in data:
        data += raw.recv(4096)
    head, rest = data.split(b'\r\n\r\n', 1)
    assert b'101' in head.split(b'\r\n')[0], head
    return raw, rest


def send_text(sock, text):
    payload = text.encode()
    mask = os.urandom(4)
    header = bytes([0x81, 0x80 | len(payload)])
    sock.sendall(header + mask + bytes(b ^ mask[i & 3] for i, b in enumerate(payload)))


def recv_frame(sock, pre=b''):
    buf = pre
    while len(buf) < 2:
        buf += sock.recv(4096)
    b0, b1 = buf[0], buf[1]
    ln = b1 & 0x7f
    off = 2
    if ln == 126:
        while len(buf) < 4:
            buf += sock.recv(4096)
        ln = struct.unpack('!H', buf[2:4])[0]
        off = 4
    elif ln == 127:
        while len(buf) < 10:
            buf += sock.recv(4096)
        ln = struct.unpack('!Q', buf[2:10])[0]
        off = 10
    while len(buf) < off + ln:
        buf += sock.recv(4096)
    return b0 & 0x0f, buf[off:off + ln], buf[off + ln:]


def main():
    global proc
    if not URL:
        proc = subprocess.Popen(
            [NODE, os.path.join(ROOT, 'relay.js')],
            cwd=ROOT,
            env={**os.environ, 'PORT': str(PORT), 'RELAY_SECRET': SECRET,
                 'PUBLIC_URL': f'http://127.0.0.1:{PORT}', 'TOKEN_TTL': '3600'},
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    wait_ready()
    pair = http_json('/agent/v1/pair/start', {'deviceName': 'CI Mac', 'platform': 'macos'})
    assert pair['deviceId'].startswith('dev_')
    assert len(pair['pairCode']) == 6
    ctl = http_json('/agent/v1/pair/complete', {'deviceId': pair['deviceId'], 'code': pair['pairCode']})
    assert ctl['deviceToken']
    c, cpre = connect(pair['deviceId'], 'controller', ctl['deviceToken'])
    a, apre = connect(pair['deviceId'], 'agent', pair['deviceToken'])
    # Drain relay control frames until both sides see ready.
    for sock, pre in ((c, cpre), (a, apre)):
        op, payload, _ = recv_frame(sock, pre)
        assert op in (1, 2), op
    send_text(c, 'hello-from-controller')
    for _ in range(5):
        op, payload, _ = recv_frame(a)
        if payload == b'hello-from-controller':
            break
    assert payload == b'hello-from-controller'
    send_text(a, 'hello-from-agent')
    for _ in range(5):
        op, payload, _ = recv_frame(c)
        if payload == b'hello-from-agent':
            break
    assert payload == b'hello-from-agent'
    c.close()
    a.close()
    print('RELAY_PAIR_OK')


if __name__ == '__main__':
    try:
        main()
    finally:
        if proc is not None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                proc.kill()
