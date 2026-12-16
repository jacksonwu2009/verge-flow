// SPDX-License-Identifier: GPL-3.0-only
// Native modules must not call N-API from the Go runtime or worker threads.
#include <napi/native_api.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include "libflow.h"

typedef struct {
    napi_async_work work;
    napi_deferred deferred;
    char *json;
    char *body;
    char *reply;
    size_t length;
    size_t body_size;
    int fd;
} Job;

static void dispose(Job *j) {
    if (j == NULL) return;
    if (j->fd >= 0) close(j->fd);
    free(j->json);
    free(j->body);
    free(j->reply);
    free(j);
}
static void execute(napi_env env, void *data) {
    Job *j = data;
    j->reply = VFHarmony(j->json,(int)j->length,j->body,(int)j->body_size,j->fd);
}
static void complete(napi_env env, napi_status result, void *data) {
    Job *j = data;
    napi_value output;
    if (result == napi_ok && j->reply &&
        napi_create_string_utf8(env,j->reply,NAPI_AUTO_LENGTH,&output)==napi_ok) {
        napi_resolve_deferred(env,j->deferred,output);
    } else {
        napi_get_undefined(env,&output);
        napi_reject_deferred(env,j->deferred,output);
    }
    napi_delete_async_work(env,j->work);
    dispose(j);
}
static napi_value run(napi_env env, napi_callback_info info) {
    size_t count = 3;
    napi_value args[3], promise, name;
    int32_t fd = -1;
    void *buffer = NULL;
    Job *j = calloc(1,sizeof(Job));
    if (!j) goto fail;
    j->fd = -1;
    if (napi_get_cb_info(env,info,&count,args,NULL,NULL)!=napi_ok || count!=3 ||
        napi_get_value_string_utf8(env,args[0],NULL,0,&j->length)!=napi_ok || j->length==0 || j->length>(2u<<20) ||
        napi_get_arraybuffer_info(env,args[1],&buffer,&j->body_size)!=napi_ok || j->body_size>(8u<<20) ||
        napi_get_value_int32(env,args[2],&fd)!=napi_ok) goto fail;
    if (fd>=0) {
        // The caller may release its descriptor before the async work runs.
        j->fd=fcntl(fd,F_DUPFD_CLOEXEC,3);
        if (j->fd<0) goto fail;
    }
    j->json=malloc(j->length+1);
    if (!j->json || napi_get_value_string_utf8(env,args[0],j->json,j->length+1,&j->length)!=napi_ok) goto fail;
    if (j->body_size) {
        if (!buffer || !(j->body=malloc(j->body_size))) goto fail;
        memcpy(j->body,buffer,j->body_size);
    }
    if (napi_create_string_utf8(env,"FlowEngine",NAPI_AUTO_LENGTH,&name)!=napi_ok ||
        napi_create_promise(env,&j->deferred,&promise)!=napi_ok ||
        napi_create_async_work(env,NULL,name,execute,complete,j,&j->work)!=napi_ok) goto fail;
    if (napi_queue_async_work(env,j->work)!=napi_ok) {
        napi_delete_async_work(env,j->work);
        goto fail;
    }
    return promise;
fail:
    dispose(j);
    napi_throw_error(env,NULL,"FlowEngine request failed");
    return NULL;
}

static napi_value init(napi_env env, napi_value exports) {
    napi_property_descriptor method = { .utf8name="run",.method=run,.attributes=napi_default };
    if (napi_define_properties(env,exports,1,&method)!=napi_ok) return NULL;
    return exports;
}
static napi_module module = {
    .nm_version=1, .nm_register_func=init, .nm_modname="vergeflow"
};
__attribute__((constructor)) static void register_flow(void) { napi_module_register(&module); }
