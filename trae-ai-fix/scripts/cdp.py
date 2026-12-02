import base64
import json
import os
import socket
import struct
import sys
import time
import urllib.request

REMOTE_PORT = 9222
LOCAL_PORT = 9223


def get_targets():
    with urllib.request.urlopen('http://127.0.0.1:%d/json/list' % LOCAL_PORT, timeout=10) as r:
        return json.loads(r.read().decode())


def fix_ws(url):
    return url.replace('127.0.0.1:%d' % REMOTE_PORT, '127.0.0.1:%d' % LOCAL_PORT)


class WS:
    def __init__(self, url):
        path = url.split('://', 1)[1]
        hostport, p = path.split('/', 1)
        host, port = hostport.rsplit(':', 1)
        self.sock = socket.create_connection((host, int(port)), timeout=15)
        key = base64.b64encode(os.urandom(16)).decode()
        req = (
            'GET /%s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
            'Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n' % (p, hostport, key)
        )
        self.sock.sendall(req.encode())
        buf = b''
        while b'\r\n\r\n' not in buf:
            buf += self.sock.recv(4096)
        head, self.buf = buf.split(b'\r\n\r\n', 1)
        if b'101' not in head.split(b'\r\n')[0]:
            raise RuntimeError('handshake failed: ' + head.decode(errors='replace')[:200])
        self.mid = 0

    def send(self, obj):
        data = json.dumps(obj).encode()
        n = len(data)
        hdr = bytearray([0x81])
        if n < 126:
            hdr.append(0x80 | n)
        elif n < 65536:
            hdr.append(0x80 | 126)
            hdr += struct.pack('>H', n)
        else:
            hdr.append(0x80 | 127)
            hdr += struct.pack('>Q', n)
        mask = os.urandom(4)
        hdr += mask
        self.sock.sendall(bytes(hdr) + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def _need(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise EOFError('closed')
            self.buf += chunk

    def recv(self):
        self._need(2)
        b1, b2 = self.buf[0], self.buf[1]
        ln = b2 & 0x7f
        off = 2
        if ln == 126:
            self._need(4)
            ln = struct.unpack('>H', self.buf[2:4])[0]
            off = 4
        elif ln == 127:
            self._need(10)
            ln = struct.unpack('>Q', self.buf[2:10])[0]
            off = 10
        self._need(off + ln)
        payload = self.buf[off:off + ln]
        self.buf = self.buf[off + ln:]
        opcode = b1 & 0x0f
        if opcode == 0x8:
            raise EOFError('ws close')
        if opcode == 0x9:
            return None
        return payload.decode(errors='replace')

    def call(self, method, params=None, wait=8):
        self.mid += 1
        mid = self.mid
        self.send({'id': mid, 'method': method, 'params': params or {}})
        deadline = time.time() + wait
        while time.time() < deadline:
            msg = self.recv()
            if msg is None:
                continue
            try:
                obj = json.loads(msg)
            except Exception:
                continue
            if obj.get('id') == mid:
                return obj
        return {'error': 'timeout'}


def find_target(kw):
    for t in get_targets():
        if kw in (t.get('url') or '') or kw in (t.get('title') or ''):
            return fix_ws(t['webSocketDebuggerUrl'])
    return None


def main():
    mode = sys.argv[1]
    if mode == 'targets':
        for t in get_targets():
            print(t.get('type'), '|', (t.get('title') or '')[:90])
        return

    if mode == 'eval':
        tgt = sys.argv[2]
        url = fix_ws(tgt) if tgt.startswith('ws') else find_target(tgt)
        if not url:
            print('target not found for', tgt)
            return
        ws = WS(url)
        r = ws.call('Runtime.evaluate', {'expression': sys.argv[3], 'returnByValue': True, 'awaitPromise': True}, wait=12)
        print(json.dumps(r, ensure_ascii=False, indent=1)[:6000])
        return

    if mode == 'reload':
        kw = sys.argv[2]
        secs = float(sys.argv[3]) if len(sys.argv) > 3 else 10
        url = find_target(kw)
        if not url:
            print('target not found for', kw)
            return
        ws = WS(url)
        ws.call('Runtime.enable')
        ws.call('Log.enable')
        ws.call('Page.enable')
        ws.call('Page.reload', {'ignoreCache': True})
        print('=== reloaded, collecting %ss ===' % secs)
        end = time.time() + secs
        while time.time() < end:
            try:
                msg = ws.recv()
            except EOFError:
                print('--- connection closed (webview destroyed) ---')
                break
            if msg is None:
                continue
            try:
                o = json.loads(msg)
            except Exception:
                continue
            m = o.get('method')
            if m == 'Runtime.exceptionThrown':
                d = o['params']['exceptionDetails']
                txt = d.get('text', '')
                exc = d.get('exception', {})
                print('EXCEPTION:', txt, '|', exc.get('description', '')[:300], '|', d.get('url', ''))
            elif m == 'Log.entryAdded':
                e = o['params']['entry']
                print('LOG[' + e.get('level', '') + ']:', e.get('text', '')[:300], '|', e.get('url', ''))
            elif m == 'Runtime.consoleAPICalled':
                t = o['params']['type']
                args = [str(a.get('value', a.get('description', '')))[:160] for a in o['params']['args']]
                print('CONSOLE[' + t + ']:', ' '.join(args)[:400])
        return

    print('unknown mode')


main()