// SPDX-License-Identifier: GPL-3.0-only
// Loaded by the standalone test HAP only. Supply a datagram pair in place of the
// OS tunnel and require a real DNS reply from the production shared library.
#include <napi/native_api.h>
#include <poll.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
static int endpoints[2] = {-1,-1};

static napi_value number(napi_env env, int n) {
    napi_value out;
    napi_create_int32(env,n,&out);
    return out;
}
static napi_value close_pair(napi_env env, napi_callback_info info) {
    for (int i=0;i!=2;++i) {
        if (endpoints[i]>=0) close(endpoints[i]);
        endpoints[i]=-1;
    }
    return number(env,0);
}
static napi_value open_pair(napi_env env, napi_callback_info info) {
    close_pair(env,info);
    if (socketpair(AF_UNIX,SOCK_DGRAM|SOCK_CLOEXEC,0,endpoints)!=0) return number(env,-1);
    return number(env,endpoints[1]);
}
static napi_value send_dns(napi_env env, napi_callback_info info) {
    unsigned char packet[]={
        0x45,0,0,55,0,1,0,0,64,17,0,0,172,29,18,1,172,29,18,2,
        0xc8,0x03,0,53,0,35,0,0, 0x42,0xb7,1,0,0,1,0,0,0,0,0,0,
        4,'f','l','o','w',4,'t','e','s','t',0,0,1,0,1
    };
    unsigned sum=0;
    for(int i=0;i<20;i+=2)sum+=(packet[i]<<8)+packet[i+1];
    while(sum>65535)sum=(sum&65535)+(sum>>16);
    sum=~sum;packet[10]=sum>>8;packet[11]=sum;
    return number(env, send(endpoints[0],packet,sizeof(packet),MSG_DONTWAIT)==sizeof(packet) ? 1 : -1);
}
static napi_value read_dns(napi_env env, napi_callback_info info) {
    struct pollfd event={.fd=endpoints[0],.events=POLLIN};
    if (poll(&event,1,0)<1) return number(env,0);
    unsigned char buffer[2048]; int n=recv(endpoints[0],buffer,sizeof(buffer),MSG_DONTWAIT);
    const unsigned char ip[4]={192,0,2,25};
    int valid=n>=55 && buffer[28]==0x42 && buffer[29]==0xb7 &&
              (buffer[30]&0x80)!=0 && !memcmp(buffer+n-4,ip,4);
    return number(env,valid?1:-1);
}
#include "stream.h"
static napi_value init(napi_env env,napi_value exports) {
    napi_property_descriptor methods[]={
        {.utf8name="openPair",.method=open_pair},
        {.utf8name="sendDns",.method=send_dns},
        {.utf8name="readDns",.method=read_dns},
        {.utf8name="closePair",.method=close_pair},
        {.utf8name="startHttp",.method=start_http},
        {.utf8name="readHttp",.method=read_http}
    };
    if(napi_define_properties(env,exports,sizeof(methods)/sizeof(methods[0]),methods)!=napi_ok) return NULL;
    return exports;
}
static napi_module module={.nm_version=1,.nm_register_func=init,.nm_modname="flowprobe"};
__attribute__((constructor)) static void register_module(void) { napi_module_register(&module); }
