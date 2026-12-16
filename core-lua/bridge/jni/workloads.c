#include <jni.h>
#include <stdint.h>

#include "lauxlib.h"
#include "lua_bridge.h"

/* The decoders of `shared_core.workloads`, for the decode benchmark alone. Their table stays at stack index 1. Calls
   are unprotected, as in lua_bridge.c. */

/* The workloads require dkjson, which scb_open doesn't look for: the app's core runs without it. */
static const char OPENER[] =
    "package.path = package.path .. ';' .. ... .. '/?.lua' return require('shared_core.workloads')";

JNIEXPORT void JNICALL Java_bench_lua_LuaWorkloads_loadWorkloads(JNIEnv *env, jobject workloads, jlong address,
                                                                 jstring dkjson_dir) {
    (void)workloads;
    lua_State *state = (lua_State *)(intptr_t)address;
    lua_settop(state, 0);
    luaL_loadstring(state, OPENER);
    const char *directory = (*env)->GetStringUTFChars(env, dkjson_dir, NULL);
    lua_pushstring(state, directory);
    (*env)->ReleaseStringUTFChars(env, dkjson_dir, directory);
    lua_call(state, 1, 1);
}

static jint count_field(lua_State *state, const char *field) {
    lua_getfield(state, 2, field);
    return (jint)lua_tointeger(state, -1);
}

static jobject decode_with(JNIEnv *env, jlong address, const char *decoder, jbyteArray body) {
    lua_State *state = (lua_State *)(intptr_t)address;
    lua_getfield(state, 1, decoder);
    push_bytes(env, state, body);
    lua_call(state, 1, 1);
    jobject decoded = NULL;
    if (lua_getfield(state, 2, "error") == LUA_TNIL) {
        decoded = new_object(env, "bench/core/IngestResult$Decoded", "(II)V", count_field(state, "accepted"),
                             count_field(state, "rejected"));
    }
    lua_settop(state, 1);
    return decoded;
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaWorkloads_decode(JNIEnv *env, jobject workloads, jlong address,
                                                             jbyteArray body) {
    (void)workloads;
    return decode_with(env, address, "decode", body);
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaWorkloads_decodeDkjson(JNIEnv *env, jobject workloads, jlong address,
                                                                   jbyteArray body) {
    (void)workloads;
    return decode_with(env, address, "decode_dkjson", body);
}
