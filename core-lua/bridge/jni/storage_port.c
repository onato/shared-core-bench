#include <jni.h>
#include <stdint.h>

#include "lauxlib.h"
#include "lua_bridge.h"
#include "scb.h"

/* The Lua core's storage port over a Kotlin `bench.core.StoragePort`: a Lua table of C functions, each a closure
   with the port in its upvalue. */

static const char PORT_OPENER[] =
    "return require('shared_core').with_port({ base_url = 'https://dummyjson.com/products', page_size = 20 }, ...)";

typedef struct {
    JavaVM *vm;
    jobject port;
} PortReference;

/* The environment of the current thread, which needn't be the one that opened the core. */
static JNIEnv *environment(const PortReference *reference) {
    JNIEnv *env;
    (*reference->vm)->GetEnv(reference->vm, (void **)&env, JNI_VERSION_1_6);
    return env;
}

/* The port's finalizer, which closing the state runs. */
static int release_port(lua_State *state) {
    PortReference *reference = lua_touserdata(state, 1);
    JNIEnv *env = environment(reference);
    (*env)->DeleteGlobalRef(env, reference->port);
    return 0;
}

/* `written` frees the local references made after this: a transaction makes its calls from one native frame, which
   would keep them all. */
static JNIEnv *begin_call(lua_State *state) {
    JNIEnv *env = environment(lua_touserdata(state, lua_upvalueindex(1)));
    (*env)->PushLocalFrame(env, 64);
    return env;
}

static jobject call_port(JNIEnv *env, lua_State *state, const char *method, const char *signature, ...) {
    PortReference *reference = lua_touserdata(state, lua_upvalueindex(1));
    jclass class = (*env)->FindClass(env, "bench/core/StoragePort");
    va_list arguments;
    va_start(arguments, signature);
    jobject result = (*env)->CallObjectMethodV(env, reference->port, (*env)->GetMethodID(env, class, method, signature),
                                               arguments);
    va_end(arguments);
    return result;
}

/* Leaves nil and `message`, encoded by Java: GetStringUTFChars gives modified UTF-8, where an emoji is two
   surrogates of 3 bytes each. */
static int failed(JNIEnv *env, lua_State *state, jstring message) {
    jmethodID encode = (*env)->GetMethodID(env, (*env)->GetObjectClass(env, message), "getBytes",
                                           "(Ljava/lang/String;)[B");
    lua_pushnil(state);
    push_bytes(env, state, (*env)->CallObjectMethod(env, message, encode, (*env)->NewStringUTF(env, "UTF-8")));
    return 2;
}

/* Ends a call that writes, leaving what it returns to Lua: true, or nil and a message. A port that throws has failed
   too: an exception left pending would crash the VM at the next JNI call. */
static int written(JNIEnv *env, lua_State *state, jobject result) {
    int returned = 1;
    jthrowable thrown = (*env)->ExceptionOccurred(env);
    (*env)->ExceptionClear(env);
    jclass error = (*env)->FindClass(env, "bench/core/StorageError");
    if (thrown != NULL) {
        jmethodID describe = (*env)->GetMethodID(env, (*env)->GetObjectClass(env, thrown), "toString",
                                                 "()Ljava/lang/String;");
        returned = failed(env, state, (*env)->CallObjectMethod(env, thrown, describe));
    } else if ((*env)->IsInstanceOf(env, result, error)) {
        jmethodID message = (*env)->GetMethodID(env, error, "getMessage", "()Ljava/lang/String;");
        returned = failed(env, state, (*env)->CallObjectMethod(env, result, message));
    } else {
        lua_pushboolean(state, 1);
    }
    (*env)->PopLocalFrame(env, NULL);
    return returned;
}

static int transaction(lua_State *state) {
    JNIEnv *env = begin_call(state);
    jobject block = new_object(env, "bench/lua/LuaBlock", "(J)V", (jlong)(intptr_t)state);
    return written(env, state, call_port(env, state, "transaction",
                                         "(Lkotlin/jvm/functions/Function0;)Lbench/core/StorageResult;", block));
}

/* Lua raises with longjmp, which must not cross the port's JVM frames below this one: hence the lua_pcall. */
JNIEXPORT jobject JNICALL Java_bench_lua_LuaBlock_run(JNIEnv *env, jobject block, jlong address) {
    (void)block;
    lua_State *state = (lua_State *)(intptr_t)address;
    lua_pushvalue(state, 1);
    /* The block returns true, or nil and a message; the message is on top too when it raises one. */
    if (lua_pcall(state, 0, 2, 0) != LUA_OK || !lua_toboolean(state, -2)) {
        return new_object(env, "bench/core/StorageError", "(Ljava/lang/String;)V", text_element(env, state, -1));
    }
    jclass unit = (*env)->FindClass(env, "kotlin/Unit");
    jfieldID instance = (*env)->GetStaticFieldID(env, unit, "INSTANCE", "Lkotlin/Unit;");
    return new_object(env, "bench/core/Stored", "(Ljava/lang/Object;)V",
                      (*env)->GetStaticObjectField(env, unit, instance));
}

static jlong integer_at(lua_State *state, int table, const char *field) {
    lua_getfield(state, table, field);
    return (jlong)lua_tointeger(state, -1);
}

static jobject row(JNIEnv *env, lua_State *state, int item) {
    /* Past the 16 local references `list` makes room for: every text leaves four behind. */
    (*env)->EnsureLocalCapacity(env, 64);
    lua_getfield(state, item, "tags");
    jobject tags = list(env, state, text_element);
    return new_object(env, "bench/core/ProductDetail",
                      "(JLjava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;DDDJ"
                      "Ljava/lang/String;Ljava/util/List;)V",
                      integer_at(state, item, "id"), text_field(env, state, item, "title"),
                      text_field(env, state, item, "description"), text_field(env, state, item, "category"),
                      text_field(env, state, item, "brand"), number_field(state, item, "price"),
                      number_field(state, item, "discount_percentage"), number_field(state, item, "rating"),
                      integer_at(state, item, "stock"), text_field(env, state, item, "thumbnail"), tags);
}

static int upsert(lua_State *state) {
    JNIEnv *env = begin_call(state);
    jlong generation = lua_tointeger(state, 2);
    lua_pushvalue(state, 1);
    return written(env, state, call_port(env, state, "upsert", "(Ljava/util/List;J)Lbench/core/StorageResult;",
                                         list(env, state, row), generation));
}

static int upsert_one(lua_State *state) {
    JNIEnv *env = begin_call(state);
    jlong generation = lua_tointeger(state, 2);
    return written(env, state, call_port(env, state, "upsertOne",
                                         "(Lbench/core/ProductDetail;J)Lbench/core/StorageResult;",
                                         row(env, state, 1), generation));
}

static int mark_missing_deleted(lua_State *state) {
    JNIEnv *env = begin_call(state);
    return written(env, state, call_port(env, state, "markMissingDeleted", "(J)Lbench/core/StorageResult;",
                                         (jlong)lua_tointeger(state, 1)));
}

static void push_port(JNIEnv *env, lua_State *state, jobject port) {
    static const luaL_Reg FUNCTIONS[] = {{"transaction", transaction}, {"upsert", upsert}, {"upsert_one", upsert_one},
                                         {"mark_missing_deleted", mark_missing_deleted}, {NULL, NULL}};
    luaL_newlibtable(state, FUNCTIONS);
    PortReference *reference = lua_newuserdatauv(state, sizeof *reference, 0);
    (*env)->GetJavaVM(env, &reference->vm);
    reference->port = (*env)->NewGlobalRef(env, port);
    lua_createtable(state, 0, 1);
    lua_pushcfunction(state, release_port);
    lua_setfield(state, -2, "__gc");
    lua_setmetatable(state, -2);
    luaL_setfuncs(state, FUNCTIONS, 1);
}

JNIEXPORT jlong JNICALL Java_bench_lua_LuaBridge_openOnPort(JNIEnv *env, jobject bridge, jstring core_dir, jobject port,
                                                            jstring calls) {
    (void)bridge;
    const char *directory = (*env)->GetStringUTFChars(env, core_dir, NULL);
    lua_State *state = scb_open(directory);
    (*env)->ReleaseStringUTFChars(env, core_dir, directory);
    if (state == NULL) {
        (*env)->ThrowNew(env, (*env)->FindClass(env, "java/lang/IllegalStateException"), scb_last_error());
        return 0;
    }
    luaL_loadstring(state, PORT_OPENER);
    push_port(env, state, port);
    const char *name = (*env)->GetStringUTFChars(env, calls, NULL);
    lua_pushstring(state, name);
    (*env)->ReleaseStringUTFChars(env, calls, name);
    lua_call(state, 2, 1);
    return (jlong)(intptr_t)state;
}
