# SPDX-License-Identifier: GPL-3.0-only
from pathlib import Path
import subprocess as sp,time,re,xml.etree.ElementTree as ET,sys,urllib.parse
import os, secrets
root=Path(os.environ["FLOW_QA_OUT"])
app='app.vergeflow.mobile'
def call(*args):
    return sp.check_output(['adb']+list(args),stderr=sp.STDOUT).decode(errors='replace')
def sh(text):return call('shell',text)
def tree(timeout=12):
    end=time.time()+timeout
    while time.time()<end:
        try:
            content=sh('uiautomator dump /data/local/tmp/flow.xml >/dev/null && cat /data/local/tmp/flow.xml')
            return ET.fromstring(content[content.index('<?xml'):])
        except Exception:time.sleep(.25)
    raise AssertionError('UI dump failed')
def label(n): return (n.get('text','') or n.get('content-desc','')).strip()
def nodes():
    return [n for n in tree().iter('node') if label(n)]
def center(n):
    l,t,r,b=map(int,re.findall(r'\d+',n.get('bounds')))
    return ((l+r)//2,(t+b)//2)
def printout():
    for n in nodes():print(label(n)[:64],*center(n))
def wait(text, timeout=10,exact=False, pos=0):
    end=time.time()+timeout
    while time.time()<end:
        ns=nodes()
        matches=[n for n in ns if (label(n)==text if exact else text in label(n))]
        if matches and len(matches)>pos:
            return matches[pos]
        time.sleep(.35)
    raise AssertionError('Missing %s on screen %s'%(text,'|'.join(label(n)[:55] for n in ns)[:470]))
def snap(name):
    data=sp.check_output(['adb','exec-out','screencap','-p'])
    (root/('release-'+name+'.png')).write_bytes(data)
    print('screenshot',name,len(data),flush=True)
def tap(text,exact=True,pos=0):
    target=wait(text,exact=exact,pos=pos)
    x,y=center(target)
    print('tap',text,x,y,flush=True)
    sh(f'input tap {x} {y}');time.sleep(.35)
def start():
    sh(f'am start -W -n {app}/.MainActivity')
def link(url,name):
    uri='clash-verge://install-config?name='+urllib.parse.quote(name)+'&url='+urllib.parse.quote(url,safe='')
    sh(f"am start -W -a android.intent.action.VIEW -d '{uri}' -p {app}")
    # The empty home screen uses the same label on its power button.
    # Wait for the incoming draft before tapping the submit action.
    wait('订阅地址',timeout=25)
    tap('导入配置')
    wait(name,timeout=30)
def probe(op,expected,enabled=True):
    nonce=secrets.randbelow(70000000)+100000
    call('shell','am','start','-n','app.vergeflow.check/.Probe','--es','op',op,'--ei','nonce',str(nonce))
    for _ in range(60):
        log=call('shell','logcat','-d','-s','FlowProbe:I')
        reply=next((line for line in reversed(log.splitlines()) if f'#{nonce} ' in line),None)
        if reply:break
        time.sleep(.25)
    else: raise AssertionError('probe timed out')
    print(reply.strip(),flush=True)
    assert 'vpn='+str(enabled).lower() in reply and expected in reply, reply
    time.sleep(.6)
def profile_switch():
    # first() leaves Flow Resource selected, with its dynamic node B saved.
    link('http://10.0.2.2:18080/sub-labels','Flow Switch')
    wait('Flow Resource',timeout=25,exact=True)
    def cards():
        names=('Flow Switch','Flow Resource')
        labels={label(n):center(n) for n in nodes()}
        return {name:labels[name] for name in names}
    def selected(name,online):
        badge=wait('使用中' if online else '已选中',timeout=30,exact=True)
        positions=cards()
        assert min(positions,key=lambda n:abs(positions[n][1]-center(badge)[1]))==name
        assert positions==original,'Profile list moved while switching'
    original=cards()
    selected('Flow Resource',False)
    tap('Flow Switch')
    selected('Flow Switch',False)
    assert 'foregroundId=' not in sh('dumpsys activity services '+app)
    tap('首页');tap('连接 VPN');wait('已连接',timeout=30,exact=True)
    probe('probe','A /probe')
    tap('配置')
    for name,route in [('Flow Resource','B'),('Flow Switch','A')]:
        tap(name)
        selected(name,True)
        probe('probe',route+' /probe')
    tap('首页');tap('断开 VPN');wait('未连接',timeout=30,exact=True)
    print('PASS profile switch',flush=True)
def first():
    start()
    wait('添加第一份配置')
    snap('First')
    link('http://10.0.2.2:18084/config','Flow Resource')
    time.sleep(3);snap('Provider')
    tap('首页');tap('连接 VPN');tap('Cancel')
    wait('未获得 VPN 授权')
    assert 'foregroundId=' not in sh('dumpsys activity services '+app)
    tap('连接 VPN');tap('OK')
    tap('Allow')
    wait('已连接',timeout=20,exact=True)
    probe('probe','A /probe')
    probe('udp','VF-ACK')
    probe('dns','192.0.2.25')
    probe('port','error=ConnectException')
    tap('代理')
    wait('动态测试 A')
    tap('动态测试 B')
    probe('load','B /load')
    tap('首页')
    snap('ProviderOnline')
    tap('断开 VPN');wait('未连接',exact=True)
    assert 'foregroundId=' not in sh('dumpsys activity services '+app)
    probe('direct','Direct local fixture',False)
    print('PASS first',flush=True)
if __name__=="__main__":
    assert re.fullmatch("emulator-[0-9]+",os.environ["ANDROID_SERIAL"])
    first()
    profile_switch()
