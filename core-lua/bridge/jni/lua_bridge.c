#include <jni.h>
#include <stdint.h>

#include "lauxlib.h"
#include "scb.h"

static const char OPENER[] =
    "return require('shared_core').open_core(..., { base_url = 'https://dummyjson.com/products', page_size = 20 })";

JNIEXPORT jlong JNICALL Java_bench_lua_LuaBridge_open(JNIEnv *env, jobject bridge, jstring core_dir, jstring db_path) {
    (void)bridge;
    const char *directory = (*env)->GetStringUTFChars(env, core_dir, NULL);
    lua_State *state = scb_open(directory);
    (*env)->ReleaseStringUTFChars(env, core_dir, directory);
    if (state == NULL) {
        (*env)->ThrowNew(env, (*env)->FindClass(env, "java/lang/IllegalStateException"), scb_last_error());
        return 0;
    }
    const char *path = (*env)->GetStringUTFChars(env, db_path, NULL);
    luaL_loadstring(state, OPENER);
    lua_pushstring(state, path);
    (*env)->ReleaseStringUTFChars(env, db_path, path);
    lua_call(state, 1, 1);
    if (lua_isnil(state, 1)) {
        scb_close(state);
        return 0;
    }
    return (jlong)(intptr_t)state;
}

JNIEXPORT void JNICALL Java_bench_lua_LuaBridge_close(JNIEnv *env, jobject bridge, jlong state) {
    (void)env;
    (void)bridge;
    scb_close((lua_State *)(intptr_t)state);
}
