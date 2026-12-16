# SPDX-License-Identifier: GPL-3.0-only
from pathlib import Path
import http.server,threading, socketserver, struct, time, ipaddress
# The servers are loopback-only end points, not relays.
def log(*line): print(time.strftime('%H:%M:%S'),*line,flush=True)
android='10.0.2.2'
def site(host):
    return f'''dns:
  enable: true
  nameserver: ["{host}:18085"]
  default-nameserver: [127.0.0.1]
  enhanced-mode: redir-host
proxy-providers:
  lab:
    type: http
    url: http://{host}:18084/nodes
    interval: 14400
    path: ./abc.yaml
rule-providers:
  lab-rules:
    type: http
    url: http://{host}:18084/rules
    behavior: domain
    format: yaml
    interval: 14400
proxy-groups:
  - name: 实验室
    type: select
    use: [lab]
rules:
  - IP-CIDR,10.0.2.2/32,DIRECT,no-resolve
  - PROCESS-NAME,app.vergeflow.check,实验室
  - RULE-SET,lab-rules,DIRECT
  - GEOSITE,cn,DIRECT
  - GEOIP,CN,DIRECT,no-resolve
  - MATCH,REJECT
'''
class Server(http.server.BaseHTTPRequestHandler):
    def log_message(self,*a):pass
    def do_GET(self):
        path=self.path
        log("request",path)
        if path.startswith('/config'):
            data=site('127.0.0.1' if 'ios' in path else android)
        elif path.startswith('/system'):
            data=Path(__file__).with_name('system.yaml').read_text()
        elif path.startswith('/rules'):
            data="payload:\n  - '+.flow.local'\n"
        elif path.startswith('/nodes'):
            host='127.0.0.1' if 'ios' in path else android
            data=f"proxies:\n  - {{ name: 动态测试 A, type: http, server: {host}, port: 18081 }}\n  - {{ name: 动态测试 B, type: http, server: {host}, port: 18082 }}\n"
        else:
            self.send_error(404);return
        data=data.encode()
        self.send_response(200)
        self.send_header('Content-Type','application/yaml')
        self.send_header('Content-Length',str(len(data)))
        self.end_headers();self.wfile.write(data)
class Echo(socketserver.BaseRequestHandler):
    def handle(self):
        d,s=self.request
        if d.startswith(b'VFUDP') and len(d)<60:
            log("echo",d)
            s.sendto(b'VF-ACK:'+d,self.client_address)
class DNS(socketserver.BaseRequestHandler):
    def handle(self):
        d,s=self.request
        if len(d)<18 or len(d)>512 or d[4:6]!=b'\x00\x01':return
        i=12; labels=[]
        while i<len(d) and 0<d[i]<=63:
            labels.append(d[i+1:i+d[i]+1]);i+=d[i]+1
        if i>=len(d) or d[i]!=0 or i+5>len(d):return
        name=b'.'.join(labels).lower()
        typ=int.from_bytes(d[i+1:i+3],'big')
        if name==b'vergeflow.test' and typ in (1,28):
            addr=ipaddress.ip_address('192.0.2.25' if typ==1 else '2001:db8::25').packed
            reply=d[:2]+b'\x81\x80\x00\x01\x00\x01\x00\x00\x00\x00'+d[12:i+5]+b'\xc0\x0c'+struct.pack('!HHIH',typ,1,60,len(addr))+addr
            log('DNS',typ,name)
        else:reply=d[:2]+b'\x81\x83\x00\x01\x00\x00\x00\x00\x00\x00'+d[12:i+5]
        s.sendto(reply,self.client_address)
servers=[http.server.ThreadingHTTPServer(('127.0.0.1',18084),Server),socketserver.UDPServer(('127.0.0.1',18085),DNS),socketserver.UDPServer(('127.0.0.1',18086),Echo)]
for s in servers:threading.Thread(target=s.serve_forever,daemon=True).start()
log('READY')
threading.Event().wait()
