#include <jni.h>
#include <stdint.h>

#include "lua.h"
#include "lua_bridge.h"

/* The probes of `shared_core.boundary`, for the boundary benchmarks alone. Their table stays at stack index 1. Calls
   are unprotected, as in lua_bridge.c. */

JNIEXPORT void JNICALL Java_bench_lua_LuaBoundary_loadProbes(JNIEnv *env, jobject probes, jlong address) {
    (void)env;
    (void)probes;
    lua_State *state = (lua_State *)(intptr_t)address;
    lua_settop(state, 0);
    lua_getglobal(state, "require");
    lua_pushliteral(state, "shared_core.boundary");
    lua_call(state, 1, 1);
}

static lua_State *push_probe(jlong address, const char *probe) {
    lua_State *state = (lua_State *)(intptr_t)address;
    lua_getfield(state, 1, probe);
    return state;
}

JNIEXPORT void JNICALL Java_bench_lua_LuaBoundary_noOp(JNIEnv *env, jobject probes, jlong address) {
    (void)env;
    (void)probes;
    lua_call(push_probe(address, "no_op"), 0, 0);
}

JNIEXPORT jstring JNICALL Java_bench_lua_LuaBoundary_echo(JNIEnv *env, jobject probes, jlong address, jbyteArray text) {
    (void)probes;
    lua_State *state = push_probe(address, "echo");
    push_bytes(env, state, text);
    lua_call(state, 1, 1);
    jstring echoed = text_element(env, state, 2);
    lua_settop(state, 1);
    return echoed;
}

JNIEXPORT jint JNICALL Java_bench_lua_LuaBoundary_bytesIn(JNIEnv *env, jobject probes, jlong address,
                                                          jbyteArray bytes) {
    (void)probes;
    lua_State *state = push_probe(address, "bytes_in");
    push_bytes(env, state, bytes);
    lua_call(state, 1, 1);
    jint count = (jint)lua_tointeger(state, 2);
    lua_settop(state, 1);
    return count;
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBoundary_records(JNIEnv *env, jobject probes, jlong address, jint count) {
    (void)probes;
    lua_State *state = push_probe(address, "records");
    lua_pushinteger(state, count);
    lua_call(state, 1, 1);
    jobject records = list(env, state, summary);
    lua_settop(state, 1);
    return records;
}

typedef struct {
    JNIEnv *env;
    jobject callback;
    jmethodID on_call;
} Callback;

static int call_back(lua_State *state) {
    const Callback *kotlin = lua_touserdata(state, lua_upvalueindex(1));
    (*kotlin->env)->CallVoidMethod(kotlin->env, kotlin->callback, kotlin->on_call, (jint)lua_tointeger(state, 1));
    return 0;
}

/* Lua keeps the closure no longer than this call, so its upvalue can point into this frame. */
JNIEXPORT void JNICALL Java_bench_lua_LuaBoundary_callback(JNIEnv *env, jobject probes, jlong address, jint times,
                                                           jobject callback) {
    (void)probes;
    Callback kotlin = {env, callback,
                       (*env)->GetMethodID(env, (*env)->GetObjectClass(env, callback), "onCall", "(I)V")};
    lua_State *state = push_probe(address, "callback");
    lua_pushinteger(state, times);
    lua_pushlightuserdata(state, &kotlin);
    lua_pushcclosure(state, call_back, 1);
    lua_call(state, 2, 0);
}
