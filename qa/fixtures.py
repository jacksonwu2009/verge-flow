# SPDX-License-Identifier: GPL-3.0-only
import http.server, socketserver, ssl, threading, time, os, hashlib
from pathlib import Path
base=Path(__file__).resolve().parent
refresh_attempts = {}
refresh_lock = threading.Lock()
def log(*args):
    print(time.strftime('%H:%M:%S'),*args,flush=True)
def fixture(host,sub,version):
    if version=='bad':return b'proxies: [ error'
    if sub.startswith('/sub-keyboard'):
        # Both the full and filtered lists must extend behind the IME.
        names = [f'QA-{i:02}' for i in range(1, 21)]
        rows = '\n'.join(f'  - {{name: {n}, type: http, server: {host}, port: 18081}}' for n in names)
        return f"""proxies:
{rows}
proxy-groups:
  - {{name: Group A, type: select, proxies: [DIRECT, {", ".join(names)}]}}
  - {{name: Group B, type: select, proxies: [DIRECT, {", ".join(names)}]}}
rules:
  - MATCH,REJECT
""".encode()
    if sub.startswith('/sub-labels'):
        # Chinese labels are deliberately mixed with Latin node IDs. Only
        # loopback fixtures are referenced, and unrelated traffic is denied.
        return f"""proxies:
  - {{name: "Line-日本-01", type: http, server: {host}, port: 18081}}
  - {{name: "Line-新加坡-02", type: http, server: {host}, port: 18082}}
proxy-groups:
  - {{name: "🚀 节点选择", type: select, proxies: ["Line-日本-01","Line-新加坡-02","⚡ 自动测速","🔮 节点直连"]}}
  - {{name: "⚡ 自动测速", type: select, proxies: ["Line-日本-01","Line-新加坡-02"]}}
  - {{name: "🔮 节点直连", type: select, proxies: [DIRECT]}}
rules:
  - IP-CIDR,192.0.2.1/32,🚀 节点选择,no-resolve
  - DOMAIN-SUFFIX,example.invalid,🔮 节点直连
  - MATCH,REJECT
""".encode()
    return f'''mixed-port: 7890
external-controller: 0.0.0.0:9090
allow-lan: true
hosts:
  "vergeflow.test": 192.0.2.25
dns:
  enable: true
  listen: 0.0.0.0:9053
  use-hosts: true
  use-system-hosts: false
  default-nameserver: [127.0.0.1]
  nameserver: ["127.0.0.1:9"]
  enhanced-mode: redir-host
proxies:
  - {{ name: "回环 A · 海蓝", type: http, server: {host}, port: 18081 }}
  - {{ name: "回环 B · 薄荷 🌿", type: http, server: {host}, port: 18082 }}
  - {{ name: "回环 C · TLS", type: trojan, server: {host}, port: 18443, password: flow-local-fixture, skip-cert-verify: true, sni: localhost }}
proxy-groups:
  - {{ name: "节点选择", type: select, proxies: ["回环 A · 海蓝", "回环 B · 薄荷 🌿", "回环 C · TLS", DIRECT] }}
  - {{ name: "开发测试", type: select, proxies: ["节点选择", DIRECT, REJECT] }}
rules:
  - IP-CIDR,192.0.2.1/32,节点选择,no-resolve
  - IP-CIDR,192.0.2.25/32,REJECT,no-resolve
  - DOMAIN-SUFFIX,vergeflow.test,开发测试
  - DOMAIN-SUFFIX,example.invalid,REJECT
  - MATCH,REJECT
'''.encode()
def fake_http(stream,tag):
    req=stream.readline(4096)
    if not req: return
    for _ in range(80):
        if stream.readline(4096) in (b'\r\n',b'\n',b''): break
    log('reply',tag,req[:68])
    if not req.startswith((b'GET ',b'HEAD ',b'POST ')): return
    path=req.split()[1].decode('ascii','replace')
    if '/hold' in path: time.sleep(10)
    payload=(tag+' '+path+' ').encode('ascii')+b'q'*(262144 if '/load' in path else 64)
    stream.write(b'HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: '+str(len(payload)).encode()+b'\r\n\r\n')
    if not req.startswith(b'HEAD '): stream.write(payload)
    stream.flush()
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self,*a):pass
    def do_CONNECT(self):
        self.connection.settimeout(12)
        tag='A' if self.server.server_port==18081 else 'B'
        log('connect',tag,self.path[:80])
        if self.server.server_port not in (18081,18082):self.send_error(403);return
        self.send_response(200);self.end_headers()
        with self.connection.makefile('rwb',buffering=0) as stream: fake_http(stream,tag)
    def do_HEAD(self):self.do_GET()
    def do_GET(self):
        v=(base/'version.txt').read_text().strip() if (base/'version.txt').exists() else "1"
        log('get',self.server.server_port,self.path[:30])
        # One unique URL per test. First import, failed refresh, successful
        # retry, invalid document, recovery. Unrelated fixtures stay unchanged.
        if self.path.startswith('/sub-retry/') and self.command == 'GET':
            with refresh_lock:
                attempt = refresh_attempts.get(self.path, 0) + 1
                refresh_attempts[self.path] = attempt
            time.sleep(.65)
            if attempt == 2:
                self.send_error(503)
                return
            v = 'bad' if attempt == 4 else '2' if attempt > 2 else '1'
        if self.path.startswith('/sub'):
            loopback = 'ios' in self.path or 'harmony' in self.path
            raw=fixture('127.0.0.1' if loopback else '10.0.2.2',self.path,v)
            self.send_response(200)
            self.send_header('Content-Type','application/yaml')
            self.send_header('Profile-Update-Interval','12')
            self.send_header('Content-Disposition',"attachment; filename*=UTF-8''Flow%20Lab.yaml")
            self.send_header('Subscription-Userinfo','upload=1073741824; download='+('4294967296' if v=='2' else '2147483648')+'; total=10737418240; expire=1824768000')
        elif self.path.startswith('/denied'):
            raw=b'<html>Forbidden 403 token is error - NEVER-ECHO-FIXTURE</html>'
            self.send_response(403)
            self.send_header('CF-Cache-Status','HIT')
        elif self.path.startswith('/broken'):
            raw=b'<html>broken</html>'
            self.send_response(200)
        elif self.path.startswith('/direct'):
            raw=b'Direct local fixture'
            self.send_response(200)
        else:
            raw=b'ok'
            self.send_response(200)
        self.send_header('Content-Length',str(len(raw)));self.end_headers()
        if self.command!='HEAD': self.wfile.write(raw)
class TLSMock(socketserver.StreamRequestHandler):
    def handle(self):
        self.connection.settimeout(12)
        with ctx.wrap_socket(self.connection, server_side=True) as conn, conn.makefile('rwb',buffering=0) as stream:
            if stream.readline(100)!=hashlib.sha224(b'flow-local-fixture').hexdigest().encode()+b'\r\n':return
            if stream.read(1)!=b'\x01':return
            typ=stream.read(1)
            n=4 if typ==b'\x01' else 16 if typ==b'\x04' else stream.read(1)[0]
            stream.read(n+4)
            log('authenticated C')
            fake_http(stream,'C')
socketserver.ThreadingTCPServer.allow_reuse_address=True
ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls_dir = Path(os.environ.get('FLOW_TLS_DIR',base))
ctx.load_cert_chain(tls_dir/'localhost.crt',tls_dir/'localhost.key')
servers=[http.server.ThreadingHTTPServer(('127.0.0.1',n),H) for n in [18080,18081,18082]]
servers+=[socketserver.ThreadingTCPServer(('127.0.0.1',18443),TLSMock)]
for s in servers:threading.Thread(target=s.serve_forever,daemon=True).start()
(base/'sample.yaml').write_bytes(fixture('10.0.2.2','', '1'))
log('READY')
threading.Event().wait()
