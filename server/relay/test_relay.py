import base64, os, socket, ssl, struct, time

URL=os.environ.get('RELAY_URL','wss://ali.rwecho.top/agent/v1')
TOKEN=os.environ['RELAY_TOKEN']
DEV='smoke-' + os.urandom(4).hex()
from urllib.parse import urlparse
parsed=urlparse(URL)
HOST=parsed.hostname or 'ali.rwecho.top'
PORT=parsed.port or 443
PATH=parsed.path or '/agent/v1'

def connect(role):
    raw=socket.create_connection((HOST,PORT),timeout=8)
    ctx=ssl.create_default_context()
    s=ctx.wrap_socket(raw,server_hostname=HOST)
    key=base64.b64encode(os.urandom(16)).decode()
    path=f'{PATH}?deviceId={DEV}&role={role}'
    req=(f'GET {path} HTTP/1.1\r\nHost: {HOST}\r\nUpgrade: websocket\r\n'
         f'Connection: Upgrade\r\nAuthorization: Bearer {TOKEN}\r\nSec-WebSocket-Key: {key}\r\n'
         f'Sec-WebSocket-Version: 13\r\n\r\n')
    s.sendall(req.encode())
    data=b''
    while b'\r\n\r\n' not in data:
        data += s.recv(4096)
    head, rest = data.split(b'\r\n\r\n',1)
    assert b'101' in head.split(b'\r\n')[0], head
    return s, rest

def send_text(s, text):
    payload=text.encode(); mask=os.urandom(4)
    hdr=bytes([0x81, 0x80 | len(payload)])
    body=bytes(b ^ mask[i & 3] for i,b in enumerate(payload))
    s.sendall(hdr+mask+body)

def recv_frame(s, pre=b''):
    buf=pre
    while len(buf)<2:
        buf += s.recv(4096)
    b0,b1=buf[0],buf[1]; ln=b1&0x7f; off=2
    if ln==126:
        while len(buf)<4: buf+=s.recv(4096)
        ln=struct.unpack('!H',buf[2:4])[0]; off=4
    elif ln==127:
        while len(buf)<10: buf+=s.recv(4096)
        ln=struct.unpack('!Q',buf[2:10])[0]; off=10
    while len(buf)<off+ln: buf+=s.recv(4096)
    return b0&0x0f, buf[off:off+ln], buf[off+ln:]

c,pre=connect('controller'); print('controller 101')
a,prea=connect('agent'); print('agent 101')
# drain ready frames
for s,pre in [(c,pre),(a,prea)]:
    op,p,rest=recv_frame(s,pre); print('ready',op,p.decode())
send_text(c,'hello-from-controller')
op,p,_=recv_frame(a)
print('agent got',op,p.decode())
assert p==b'hello-from-controller'
send_text(a,'hello-from-agent')
op,p,_=recv_frame(c)
print('controller got',op,p.decode())
assert p==b'hello-from-agent'
c.close(); a.close()
print('RELAY_PAIR_OK')
