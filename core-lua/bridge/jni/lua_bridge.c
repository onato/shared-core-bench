#include <jni.h>

#include "scb.h"

JNIEXPORT jstring JNICALL Java_bench_lua_LuaBridge_version(JNIEnv *env, jobject bridge) {
    (void)bridge;
    return (*env)->NewStringUTF(env, scb_version());
}
