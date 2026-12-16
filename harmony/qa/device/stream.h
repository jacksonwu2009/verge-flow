// SPDX-License-Identifier: GPL-3.0-only
// Tiny TCP client on the socket pair. The destination and the HTTP proxy
// replies below are synthetic. Neither endpoint forwards to the Internet.
#include <netinet/in.h>
static uint16_t stream_port = 48510;
static uint32_t sent_seq, received_seq;
static int handshake;
static char response[4096];
static size_t response_len;
static void put16(unsigned char *p, uint16_t v) {
    v=htons(v);memcpy(p,&v,2);
}
static void put32(unsigned char *p, uint32_t v) {
    v=htonl(v);memcpy(p,&v,4);
}
static uint16_t sum16(unsigned char *p,size_t n) {
    uint32_t v=0;
    for(;n>=2;n-=2,p+=2)v+=((unsigned)p[0]<<8)+p[1];
    if(n)v+=(unsigned)p[0]<<8;
    while(v>65535)v=(v&65535)+(v>>16);
    return (uint16_t)~v;
}
static int frame(unsigned char flags,const char *data) {
    size_t n=strlen(data);
    unsigned char packet[256]={0x45,0,0,0,0,1,0,0,64,6,0,0,172,29,18,1,192,0,2,1};
    if(n>sizeof(packet)-40)return -1;
    put16(packet+2,(uint16_t)(40+n));
    put16(packet+10,sum16(packet,20));
    put16(packet+20,stream_port);
    put16(packet+22,8080);
    put32(packet+24,sent_seq);put32(packet+28,received_seq);
    packet[32]=0x50;packet[33]=flags;packet[34]=0x77;
    memcpy(packet+40,data,n);
    unsigned char pseudo[256]={172,29,18,1,192,0,2,1,0,6};
    put16(pseudo+10,(uint16_t)(20+n));memcpy(pseudo+12,packet+20,20+n);
    put16(packet+36,sum16(pseudo,32+n));
    if(send(endpoints[0],packet,40+n,MSG_DONTWAIT)!=(ssize_t)(40+n))return -1;
    sent_seq+=(uint32_t)n+!!(flags&2);
    return 1;
}
static napi_value start_http(napi_env env,napi_callback_info info) {
    stream_port++;handshake=0;sent_seq=123456;received_seq=0;response_len=0;
    return number(env,frame(2,""));
}
static napi_value read_http(napi_env env,napi_callback_info info) {
    unsigned char b[2048];
    for (int attempt=0;attempt<8;attempt++) {
        int n=recv(endpoints[0],b,sizeof(b),MSG_DONTWAIT);
        if(n<0)break;
        if(n<40||b[9]!=6||(((unsigned)b[22]<<8)|b[23])!=stream_port)continue;
        uint32_t s;memcpy(&s,b+24,sizeof(s));s=ntohl(s);
        if(!handshake) {
            if((b[33]&0x12)!=0x12)return number(env,-2);
            received_seq=s+1;
            if(frame(16,"")<0 || frame(24,"GET /flow HTTP/1.1\r\nHost: flow.test\r\nConnection: close\r\n\r\n")<0)return number(env,-3);
            handshake=1;
            continue;
        }
        size_t pos=20+(b[32]>>4)*4;
        if(pos<40||pos>(size_t)n)return number(env,-4);
        size_t len=(size_t)n-pos;
        if(len>0 && received_seq==s) {
            if(response_len+len>=sizeof(response))return number(env,-5);
            memcpy(response+response_len,b+pos,len);
            response_len+=len;response[response_len]=0;
            received_seq+=(uint32_t)len;
            frame(16,"");
            int answer=strstr(response,"vf-blue")?1:strstr(response,"vf-mint")?2:0;
            if(answer) {frame(20,"");return number(env,answer);}
        }
        if(b[33]&5)return number(env,-6);
    }
    return number(env,0);
}
