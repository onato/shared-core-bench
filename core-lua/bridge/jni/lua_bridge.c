#include <jni.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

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

/* The core stays at stack index 1 and a call's result is read at index 2. Calls are unprotected: an error raised
   past the core is a bug, and Lua's panic handler prints its message and aborts. */

static lua_State *push_method(jlong address, const char *method) {
    lua_State *state = (lua_State *)(intptr_t)address;
    lua_getfield(state, 1, method);
    lua_pushvalue(state, 1);
    return state;
}

static jlong integer_field(lua_State *state, const char *field) {
    lua_getfield(state, 2, field);
    return lua_tointeger(state, -1);
}

/* For a field that is always ASCII, as the URL is: only there are UTF-8's bytes also the UTF-16 units. */
static jstring ascii_field(JNIEnv *env, lua_State *state, const char *field) {
    lua_getfield(state, 2, field);
    size_t length;
    const char *bytes = lua_tolstring(state, -1, &length);
    jchar *units = malloc(length * sizeof *units);
    for (size_t i = 0; i < length; i++) {
        units[i] = (jchar)bytes[i];
    }
    jstring string = (*env)->NewString(env, units, (jsize)length);
    free(units);
    return string;
}

static jobject new_object(JNIEnv *env, const char *type, const char *constructor, ...) {
    jclass class = (*env)->FindClass(env, type);
    va_list arguments;
    va_start(arguments, constructor);
    jobject object = (*env)->NewObjectV(env, class, (*env)->GetMethodID(env, class, "<init>", constructor), arguments);
    va_end(arguments);
    return object;
}

/* The one instance of a Kotlin `data object`. */
static jobject data_object(JNIEnv *env, lua_State *state, const char *type) {
    jclass class = (*env)->FindClass(env, type);
    const char *signature = lua_pushfstring(state, "L%s;", type);
    return (*env)->GetStaticObjectField(env, class, (*env)->GetStaticFieldID(env, class, "INSTANCE", signature));
}

static jobject ingest_result(JNIEnv *env, lua_State *state) {
    static const char *const ERRORS[] = {"unknown-request", "invalid-json", "not-a-product-page", "storage-failed",
                                         NULL};
    static const char *const TYPES[] = {
        "bench/lua/IngestResult$UnknownRequest", "bench/lua/IngestResult$InvalidJson",
        "bench/lua/IngestResult$NotAProductPage", "bench/lua/IngestResult$StorageFailed"};
    if (lua_getfield(state, 2, "error") == LUA_TNIL) {
        return new_object(env, "bench/lua/IngestResult$Ingested", "(JJ)V", integer_field(state, "accepted"),
                          integer_field(state, "rejected"));
    }
    if (strcmp(lua_tostring(state, -1), "http-status") == 0) {
        return new_object(env, "bench/lua/IngestResult$HttpStatus", "(I)V", (jint)integer_field(state, "status"));
    }
    return data_object(env, state, TYPES[luaL_checkoption(state, -1, NULL, ERRORS)]);
}

static jobject stats_result(JNIEnv *env, lua_State *state) {
    /* The core has no other error than "storage-failed". */
    if (lua_getfield(state, 2, "error") != LUA_TNIL) {
        return data_object(env, state, "bench/lua/StatsResult$StorageFailed");
    }
    return new_object(env, "bench/lua/StatsResult$Stats", "(JJ)V", integer_field(state, "product_count"),
                      integer_field(state, "deleted_count"));
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBridge_nextFetch(JNIEnv *env, jobject bridge, jlong address) {
    (void)bridge;
    lua_State *state = push_method(address, "next_fetch");
    lua_call(state, 1, 1);
    jobject request = NULL;
    if (!lua_isnil(state, 2)) {
        request = new_object(env, "bench/lua/FetchRequest", "(JLjava/lang/String;)V",
                             integer_field(state, "request_id"), ascii_field(env, state, "url"));
    }
    lua_settop(state, 1);
    return request;
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBridge_ingest(JNIEnv *env, jobject bridge, jlong address, jlong request_id,
                                                          jint status, jbyteArray body) {
    (void)bridge;
    lua_State *state = push_method(address, "ingest");
    lua_pushinteger(state, request_id);
    lua_pushinteger(state, status);
    jbyte *bytes = (*env)->GetByteArrayElements(env, body, NULL);
    lua_pushlstring(state, (const char *)bytes, (size_t)(*env)->GetArrayLength(env, body));
    (*env)->ReleaseByteArrayElements(env, body, bytes, JNI_ABORT);
    lua_call(state, 4, 1);
    jobject result = ingest_result(env, state);
    lua_settop(state, 1);
    return result;
}

JNIEXPORT void JNICALL Java_bench_lua_LuaBridge_refresh(JNIEnv *env, jobject bridge, jlong address) {
    (void)env;
    (void)bridge;
    lua_State *state = push_method(address, "refresh");
    lua_call(state, 1, 1);
    lua_settop(state, 1);
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBridge_stats(JNIEnv *env, jobject bridge, jlong address) {
    (void)bridge;
    lua_State *state = push_method(address, "stats");
    lua_call(state, 1, 1);
    jobject result = stats_result(env, state);
    lua_settop(state, 1);
    return result;
}

JNIEXPORT void JNICALL Java_bench_lua_LuaBridge_close(JNIEnv *env, jobject bridge, jlong state) {
    (void)env;
    (void)bridge;
    scb_close((lua_State *)(intptr_t)state);
}
