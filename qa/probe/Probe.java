// SPDX-License-Identifier: GPL-3.0-only
package app.vergeflow.check;
import android.app.*;
import android.content.*;
import android.os.*;
import android.net.*;
import android.widget.*;
import java.io.*;
import java.net.*;
public class Probe extends Activity {
    protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        TextView view = new TextView(this); setContentView(view);
        String op=getIntent().getStringExtra("op"); final String test=op==null?"probe":op;
        if (test.startsWith("clip") || test.equals("share")) {
            // Only fixed loopback fixtures. Never read the user's clipboard.
            String a="http://10.0.2.2:18080/sub?t=a%2Bb+c&x=1";
            String b="http://10.0.2.2:18080/broken";
            ClipData data;
            switch(test) {
                case "cliphtml": data=ClipData.newHtmlText("lab","复制订阅","<a href=\""+a.replace("&","&amp;")+"\">复制订阅</a>");break;
                case "clipuri": data=ClipData.newRawUri("lab",Uri.parse(a));break;
                case "clipfirst": data=ClipData.newPlainText("lab",b);break;
                case "clipmany": data=ClipData.newPlainText("lab","帮助 "+b);data.addItem(new ClipData.Item("订阅地址："+a));break;
                case "cliptitle": data=ClipData.newPlainText("lab","[复制订阅]("+a+")");break;
                case "clipyaml": data=ClipData.newPlainText("lab","mode: rule\nproxies: []\ndns:\n  nameserver: [https://dns.invalid/dns-query]\nrules:\n- MATCH,DIRECT");break;
                case "clipbad": data=ClipData.newPlainText("lab","没有网址的分享标题");break;
                case "share": data=null;break;
                default: data=ClipData.newPlainText("lab",a);
            }
            view.setText("Verge Flow clipboard fixture");
            view.postDelayed(()->{
                if (data==null) {
                    Intent send=new Intent(Intent.ACTION_SEND).setType("text/plain").setPackage("app.vergeflow.mobile");
                    send.putExtra(Intent.EXTRA_TEXT,"订阅地址："+a);
                    startActivity(send);
                } else {
                    android.content.ClipboardManager cb = getSystemService(android.content.ClipboardManager.class);
                    PersistableBundle flags=new PersistableBundle();
                    flags.putBoolean("android.content.extra.IS_SENSITIVE",true);
                    data.getDescription().setExtras(flags);
                    cb.setPrimaryClip(data);
                }
                finish();
            },650);
            return;
        }
        int nonce=getIntent().getIntExtra("nonce",0);
        ConnectivityManager cm=getSystemService(ConnectivityManager.class);
        new Thread(() -> {
            Network network=cm.getActiveNetwork();
            NetworkCapabilities caps=cm.getNetworkCapabilities(network);
            boolean vpn=caps!=null&&caps.hasTransport(4);
            String result;
            try {
                if(test.equals("system")){
                    // Send a DNS wire query to the VPN. A normal lookup of localhost
                    // here would just consult the probe app's own OS hosts file.
                    try(DatagramSocket s=new DatagramSocket()){
                        s.setSoTimeout(6000);
                        byte[] q={0x2d,0x44,1,0,0,1,0,0,0,0,0,0,9,'l','o','c','a','l','h','o','s','t',0,0,1,0,1};
                        s.send(new DatagramPacket(q,q.length,InetAddress.getByName("172.29.18.2"),53));
                        DatagramPacket packet=new DatagramPacket(new byte[2048],2048);
                        s.receive(packet);
                        byte[] b=packet.getData();
                        int count=((b[6]&255)<<8)|(b[7]&255);
                        int n=packet.getLength();
                        boolean ok=n>=q.length+14 && b[0]==q[0] && b[1]==q[1] && (b[2]&128)!=0 &&
                           (b[3]&15)==0 && count>0 && b[n-4]==127 && b[n-3]==0 && b[n-2]==0 && b[n-1]==1;
                        result=ok?"system=127.0.0.1":"system-failed rcode="+(b[3]&15)+" count="+count;
                    }
                }else if(test.equals("udp")){
                    try(DatagramSocket s = new DatagramSocket()){
                        s.setSoTimeout(4000);
                        byte[] bytes=("VFUDP-"+nonce).getBytes("UTF-8");
                        s.send(new DatagramPacket(bytes,bytes.length,InetAddress.getByName("10.0.2.2"),18086));
                        DatagramPacket res=new DatagramPacket(new byte[1024],1024);
                        s.receive(res);
                        result=new String(res.getData(),0,res.getLength(),"UTF-8");
                    }
                }else if(test.equals("allDNS")){
                    result=java.util.Arrays.toString(InetAddress.getAllByName("vergeflow.test"));
                }else if(test.equals("dns")){
                    result="dns="+InetAddress.getByName("vergeflow.test").getHostAddress();
                } else if(test.equals("port")){
                    try (Socket s=new Socket()){s.connect(new InetSocketAddress("127.0.0.1",7890),2000);result="open";}
                }else{
                    boolean direct=test.equals("direct");
                    try(Socket s=new Socket()){
                        s.setSoTimeout(16000);
                        s.connect(new InetSocketAddress(direct?"10.0.2.2":"192.0.2.1",direct?18080:8080),4000);
                        String path=(direct?"direct":test.equals("load")?"load":test.equals("hold")?"hold":"probe");
                        s.getOutputStream().write(("GET /"+path+"?id="+nonce+" HTTP/1.1\r\nHost: flow.test\r\nConnection: close\r\n\r\n").getBytes("UTF-8"));
                        s.getOutputStream().flush();
                        ByteArrayOutputStream out=new ByteArrayOutputStream();
                        byte[] b=new byte[8192]; int n;
                        while ((n=s.getInputStream().read(b))>0&&out.size()<500000) out.write(b,0,n);
                        String all=out.toString("UTF-8"); int pos=all.indexOf("\r\n\r\n");
                        result=pos<0?"no-response":all.substring(pos+4,Math.min(all.length(),pos+40))+" bytes="+(all.length()-pos-4);
                    }
                }
            }catch(Exception e){result="error="+e.getClass().getSimpleName();}
            final String msg=test+" #"+nonce+" vpn="+vpn+" "+result;
            android.util.Log.i("FlowProbe",msg);
            runOnUiThread(() -> {view.setText(msg);finish();});
        }).start();
    }
}
