// SPDX-License-Identifier: GPL-3.0-only
#include <jni.h>
#include <pthread.h>
#include <string.h>
#include <stdlib.h>
#include "_cgo_export.h"

static JavaVM *vm;
static jobject vpn;
static jmethodID protect_method, owner_method;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *machine, void *reserved) {
    vm = machine;
    return JNI_VERSION_1_6;
}
static JNIEnv* environment(int *attached) {
    JNIEnv *env = NULL;
    const jint state = (*vm)->GetEnv(vm,(void **)&env,JNI_VERSION_1_6);
    if (state == JNI_EDETACHED) {
        if ((*vm)->AttachCurrentThread(vm,&env,NULL)!=JNI_OK) return NULL;
        *attached = 1;
    } else if (state!=JNI_OK) return NULL;
    return env;
}
int protect_socket(int fd) {
    int attached = 0, ok = 0;
    JNIEnv *env = environment(&attached);
    if (!env) return 0;
    pthread_mutex_lock(&lock);
    if (!vpn) ok = 2;
    jobject service = vpn ? (*env)->NewLocalRef(env, vpn) : NULL;
    jmethodID method = protect_method;
    pthread_mutex_unlock(&lock);
    if (service) {
        ok = (*env)->CallBooleanMethod(env,service,method,(jint)fd)==JNI_TRUE;
        (*env)->DeleteLocalRef(env,service);
    }
    if ((*env)->ExceptionCheck(env)) { (*env)->ExceptionClear(env); ok = 0; }
    if (attached) (*vm)->DetachCurrentThread(vm);
    return ok;
}
char *owner_package(int proto, const char *src, int sport, const char *dst, int dport) {
    int attached = 0;
    char *out = NULL;
    JNIEnv *env = environment(&attached);
    if (!env) return NULL;
    pthread_mutex_lock(&lock);
    jobject service = vpn ? (*env)->NewLocalRef(env,vpn) : NULL;
    jmethodID method = owner_method;
    pthread_mutex_unlock(&lock);
    if (service) {
        jstring a=(*env)->NewStringUTF(env,src), b=(*env)->NewStringUTF(env,dst);
        jstring name=(*env)->CallObjectMethod(env,service,method,proto,a,sport,b,dport);
        if ((*env)->ExceptionCheck(env)) {(*env)->ExceptionClear(env);name=NULL;}
        if (name) {
            const char *p=(*env)->GetStringUTFChars(env,name,NULL);
            if (p){ out=strdup(p); (*env)->ReleaseStringUTFChars(env,name,p); }
            (*env)->DeleteLocalRef(env,name);
        }
        (*env)->DeleteLocalRef(env,a); (*env)->DeleteLocalRef(env,b);
        (*env)->DeleteLocalRef(env,service);
    }
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    if (attached) (*vm)->DetachCurrentThread(vm);
    return out;
}
JNIEXPORT jboolean JNICALL Java_app_vergeflow_mobile_Core_bindService(
    JNIEnv *env,jobject obj,jobject service) {
    jmethodID p=NULL, o=NULL;
    if(service) {
        jclass cls=(*env)->GetObjectClass(env,service);
        if(!cls)return JNI_FALSE;
        p=(*env)->GetMethodID(env,cls,"protect","(I)Z");
        o=(*env)->GetMethodID(env,cls,"ownerPackage","(ILjava/lang/String;ILjava/lang/String;I)Ljava/lang/String;");
        (*env)->DeleteLocalRef(env,cls);
        if(!p||!o)return JNI_FALSE;
    }
    jobject ref=service?(*env)->NewGlobalRef(env,service):NULL;
    if(service&&!ref)return JNI_FALSE;
    pthread_mutex_lock(&lock);
    if(vpn) (*env)->DeleteGlobalRef(env,vpn);
    vpn=ref;protect_method=p;owner_method=o;
    pthread_mutex_unlock(&lock);
    return JNI_TRUE;
}
// JNI strings use modified UTF-8. Exchange ordinary UTF-8 buffers to keep emoji and international names intact.
JNIEXPORT jbyteArray JNICALL Java_app_vergeflow_mobile_Core_call(
    JNIEnv *env,jobject obj,jbyteArray request,jbyteArray body,jint fd){
    jint n=(*env)->GetArrayLength(env,request);
    jint len=body?(*env)->GetArrayLength(env,body):0;
    jbyte *data=(*env)->GetByteArrayElements(env,request,NULL);
    if(!data)return NULL;
    jbyte *raw=len?(*env)->GetByteArrayElements(env,body,NULL):NULL;
    char *result=VFCall((char*)data,n,(char*)raw,len,fd);
    (*env)->ReleaseByteArrayElements(env,request,data,JNI_ABORT);
    if(raw)(*env)->ReleaseByteArrayElements(env,body,raw,JNI_ABORT);
    if(!result)return NULL;
    jsize size=(jsize)strlen(result);
    jbyteArray output=(*env)->NewByteArray(env,size);
    if(output)(*env)->SetByteArrayRegion(env,output,0,size,(jbyte*)result);
    free(result);
    return output;
}
