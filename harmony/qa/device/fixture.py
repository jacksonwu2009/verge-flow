#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# Local, synthetic subscription + HTTP fixtures. No outbound network access.
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Thread
from urllib.parse import urlsplit
from contextlib import ExitStack

SAMPLE = """proxies:
  - {name: 回环 A · 海蓝, type: http, server: 127.0.0.1, port: 45832}
  - {name: 回环 B · 青绿, type: http, server: 127.0.0.1, port: 45833}
proxy-groups:
  - name: 🚀 节点选择
    type: select
    proxies: [回环 A · 海蓝, 回环 B · 青绿]
rules:
  - DOMAIN-SUFFIX,example.invalid,DIRECT
  - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve
  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
  - GEOIP,LAN,DIRECT,no-resolve
  - MATCH,🚀 节点选择
"""

class Lab(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass
    protocol_version='HTTP/1.1'
    def do_CONNECT(self):
        # Answer the fixture request here. No forwarding and no DNS lookup.
        port = self.server.server_port
        if port not in (45832,45833) or self.path != '192.0.2.1:8080':
            self.send_error(403)
            return
        self.connection.settimeout(8)
        self.send_response_only(200, 'Connection Established')
        self.end_headers()
        self.wfile.flush()
        line = self.rfile.readline(1024).split()
        if len(line)!=3 or line[0] not in (b'GET',b'HEAD') or line[1] not in (b'/flow',b'/delay'):
            return
        for _ in range(32):
            if self.rfile.readline(2048) in (b'',b'\r\n',b'\n'):
                break
        payload = (b'vf-blue' if port == 45832 else b'vf-mint') if line[1]==b'/flow' else b''
        self.send_response_only(200 if payload else 204)
        self.send_header('Content-Length',str(len(payload)))
        self.send_header('Connection','close')
        self.end_headers()
        self.wfile.write(payload)
        self.wfile.flush()
        print('OK   '+str(port)+'  '+line[1].decode(),flush=True)
    def do_GET(self):
        port = self.server.server_port
        path = urlsplit(self.path).path
        if port == 45831 and path == '/lab':
            payload = SAMPLE.encode()
            self.send_response(200)
            self.send_header('Content-Type','application/yaml')
            self.send_header('Content-Disposition','attachment; filename="Flow Lab"')
            self.send_header('Profile-Update-Interval','8')
            self.send_header('Subscription-Userinfo','upload=1073741824; download=2147483648; total=10737418240')
            print("OK   subscription",flush=True)
        elif port == 45831 and path == '/denied':
            payload = b'Invalid token'
            self.send_response(403)
            self.send_header('CF-Cache-Status','HIT')
            print("OK   403",flush=True)
        elif port in (45832,45833) and path in ('/flow','/delay'):
            payload = (b'vf-blue' if port == 45832 else b'vf-mint') if path == '/flow' else b''
            self.send_response(200 if payload else 204)
            print('OK   '+str(port)+'  '+path,flush=True)
        else:
            self.send_error(404)
            return
        self.send_header('Content-Length', str(len(payload)))
        self.send_header('Connection','close')
        self.end_headers()
        self.wfile.write(payload)

if __name__ == '__main__':
    with ExitStack() as stack:
        servers = [stack.enter_context(ThreadingHTTPServer(('127.0.0.1',n),Lab)) for n in (45831,45832,45833)]
        for server in servers[1:]:
            Thread(target=server.serve_forever,daemon=True).start()
        print('Flow test endpoints ready',flush=True)
        servers[0].serve_forever()
