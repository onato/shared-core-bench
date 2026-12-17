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

static jobject call_port(JNIEnv *env, lua_State *state, enum JavaMethod method, ...) {
    PortReference *reference = lua_touserdata(state, lua_upvalueindex(1));
    va_list arguments;
    va_start(arguments, method);
    jobject result = (*env)->CallObjectMethodV(env, reference->port, java_method(method), arguments);
    va_end(arguments);
    return result;
}

/* Encoded by Java: GetStringUTFChars gives modified UTF-8, where an emoji is two surrogates of 3 bytes each. */
static void push_text(JNIEnv *env, lua_State *state, jobject text) {
    push_bytes(env, state, (*env)->CallObjectMethod(env, text, java_method(STRING_GET_BYTES), utf8()));
}

/* Leaves nil and `message`. */
static int failed(JNIEnv *env, lua_State *state, jstring message) {
    lua_pushnil(state);
    push_text(env, state, message);
    return 2;
}

/* Ends a call that writes, leaving what it returns to Lua: true, or nil and a message. A port that throws has failed
   too: an exception left pending would crash the VM at the next JNI call. */
static int written(JNIEnv *env, lua_State *state, jobject result) {
    int returned = 1;
    jthrowable thrown = (*env)->ExceptionOccurred(env);
    (*env)->ExceptionClear(env);
    if (thrown != NULL) {
        returned = failed(env, state, (*env)->CallObjectMethod(env, thrown, java_method(OBJECT_TO_STRING)));
    } else if ((*env)->IsInstanceOf(env, result, java_class(STORAGE_ERROR))) {
        returned = failed(env, state, (*env)->CallObjectMethod(env, result, java_method(STORAGE_ERROR_GET_MESSAGE)));
    } else {
        lua_pushboolean(state, 1);
    }
    (*env)->PopLocalFrame(env, NULL);
    return returned;
}

static int transaction(lua_State *state) {
    JNIEnv *env = begin_call(state);
    jobject block = construct(env, NEW_LUA_BLOCK, (jlong)(intptr_t)state);
    return written(env, state, call_port(env, state, PORT_TRANSACTION, block));
}

/* Lua raises with longjmp, which must not cross the port's JVM frames below this one: hence the lua_pcall. */
JNIEXPORT jobject JNICALL Java_bench_lua_LuaBlock_run(JNIEnv *env, jobject block, jlong address) {
    (void)block;
    lua_State *state = (lua_State *)(intptr_t)address;
    lua_pushvalue(state, 1);
    /* The block returns true, or nil and a message; the message is on top too when it raises one. */
    if (lua_pcall(state, 0, 2, 0) != LUA_OK || !lua_toboolean(state, -2)) {
        return construct(env, NEW_STORAGE_ERROR, text_element(env, state, -1));
    }
    return construct(env, NEW_STORED, static_value(env, UNIT_INSTANCE));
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
    return construct(env, NEW_CORE_DETAIL, integer_at(state, item, "id"), text_field(env, state, item, "title"),
                     text_field(env, state, item, "description"), text_field(env, state, item, "category"),
                     text_field(env, state, item, "brand"), number_field(state, item, "price"),
                     number_field(state, item, "discount_percentage"), number_field(state, item, "rating"),
                     integer_at(state, item, "stock"), text_field(env, state, item, "thumbnail"), tags);
}

static int upsert(lua_State *state) {
    JNIEnv *env = begin_call(state);
    jlong generation = lua_tointeger(state, 2);
    lua_pushvalue(state, 1);
    return written(env, state, call_port(env, state, PORT_UPSERT, list(env, state, row), generation));
}

static int upsert_one(lua_State *state) {
    JNIEnv *env = begin_call(state);
    jlong generation = lua_tointeger(state, 2);
    return written(env, state, call_port(env, state, PORT_UPSERT_ONE, row(env, state, 1), generation));
}

static int mark_missing_deleted(lua_State *state) {
    JNIEnv *env = begin_call(state);
    return written(env, state, call_port(env, state, PORT_MARK_MISSING_DELETED, (jlong)lua_tointeger(state, 1)));
}

/* Ends a call that reads, leaving what `push` makes of the stored value to Lua, or nil and a message. The result is NULL
   when the port threw. */
static int answered(JNIEnv *env, lua_State *state, jobject result, void (*push)(JNIEnv *, lua_State *, jobject)) {
    if (result == NULL || (*env)->IsInstanceOf(env, result, java_class(STORAGE_ERROR))) {
        return written(env, state, result);
    }
    push(env, state, (*env)->CallObjectMethod(env, result, java_method(STORED_GET_VALUE)));
    (*env)->PopLocalFrame(env, NULL);
    return 1;
}

/* Pushes the array of what `push` makes of each element. Each turn frees its JNI local references. */
static void push_list(JNIEnv *env, lua_State *state, jobject list, void (*push)(JNIEnv *, lua_State *, jobject)) {
    jint size = (*env)->CallIntMethod(env, list, java_method(LIST_SIZE));
    lua_createtable(state, size, 0);
    for (jint i = 0; i < size; i++) {
        (*env)->PushLocalFrame(env, 64);
        push(env, state, (*env)->CallObjectMethod(env, list, java_method(LIST_GET), i));
        lua_rawseti(state, -2, i + 1);
        (*env)->PopLocalFrame(env, NULL);
    }
}

/* Each sets a field of the table on top of the stack to what the Kotlin object's `getter` returns. */

static void set_integer(JNIEnv *env, lua_State *state, const char *field, jobject object, enum JavaMethod getter) {
    lua_pushinteger(state, (*env)->CallLongMethod(env, object, java_method(getter)));
    lua_setfield(state, -2, field);
}

static void set_number(JNIEnv *env, lua_State *state, const char *field, jobject object, enum JavaMethod getter) {
    lua_pushnumber(state, (*env)->CallDoubleMethod(env, object, java_method(getter)));
    lua_setfield(state, -2, field);
}

/* A null text leaves the field out, as nil does in Lua. */
static void set_text(JNIEnv *env, lua_State *state, const char *field, jobject object, enum JavaMethod getter) {
    jobject text = (*env)->CallObjectMethod(env, object, java_method(getter));
    if (text != NULL) {
        push_text(env, state, text);
        lua_setfield(state, -2, field);
    }
}

static void push_summary(JNIEnv *env, lua_State *state, jobject summary) {
    lua_createtable(state, 0, 6);
    set_integer(env, state, "id", summary, CORE_SUMMARY_GET_ID);
    set_text(env, state, "title", summary, CORE_SUMMARY_GET_TITLE);
    set_number(env, state, "price", summary, CORE_SUMMARY_GET_PRICE);
    set_number(env, state, "discounted_price", summary, CORE_SUMMARY_GET_DISCOUNTED_PRICE);
    set_number(env, state, "rating", summary, CORE_SUMMARY_GET_RATING);
    set_text(env, state, "thumbnail", summary, CORE_SUMMARY_GET_THUMBNAIL);
}

static void push_summaries(JNIEnv *env, lua_State *state, jobject summaries) {
    push_list(env, state, summaries, push_summary);
}

/* The stored columns and the tags, or nil when there is no product; the core adds the rating bucket and the stock
   status itself. */
static void push_detail(JNIEnv *env, lua_State *state, jobject detail) {
    if (detail == NULL) {
        lua_pushnil(state);
        return;
    }
    lua_createtable(state, 0, 14);
    set_integer(env, state, "id", detail, CORE_DETAIL_GET_ID);
    set_text(env, state, "title", detail, CORE_DETAIL_GET_TITLE);
    set_text(env, state, "description", detail, CORE_DETAIL_GET_DESCRIPTION);
    set_text(env, state, "category", detail, CORE_DETAIL_GET_CATEGORY);
    set_text(env, state, "brand", detail, CORE_DETAIL_GET_BRAND);
    set_number(env, state, "price", detail, CORE_DETAIL_GET_PRICE);
    set_number(env, state, "discount_percentage", detail, CORE_DETAIL_GET_DISCOUNT_PERCENTAGE);
    set_number(env, state, "discounted_price", detail, CORE_DETAIL_GET_DISCOUNTED_PRICE);
    set_number(env, state, "rating", detail, CORE_DETAIL_GET_RATING);
    set_integer(env, state, "stock", detail, CORE_DETAIL_GET_STOCK);
    set_text(env, state, "thumbnail", detail, CORE_DETAIL_GET_THUMBNAIL);
    push_list(env, state, (*env)->CallObjectMethod(env, detail, java_method(CORE_DETAIL_GET_TAGS)), push_text);
    lua_setfield(state, -2, "tags");
}

static void push_names(JNIEnv *env, lua_State *state, jobject names) {
    push_list(env, state, names, push_text);
}

static void push_stats(JNIEnv *env, lua_State *state, jobject stats) {
    lua_createtable(state, 0, 2);
    set_integer(env, state, "product_count", stats, CORE_STATS_GET_PRODUCT_COUNT);
    set_integer(env, state, "deleted_count", stats, CORE_STATS_GET_DELETED_COUNT);
}

/* The boxed price bound of the filters at stack index 1, or NULL when they have none. */
static jobject price_bound(JNIEnv *env, lua_State *state, const char *field) {
    if (lua_getfield(state, 1, field) == LUA_TNIL) {
        return NULL;
    }
    return construct(env, NEW_DOUBLE, lua_tonumber(state, -1));
}

static jobject sort_of(JNIEnv *env, lua_State *state) {
    static const char *const NAMES[] = {"id", "price-asc", "price-desc", "rating-desc", NULL};
    static const enum JavaField CONSTANTS[] = {SORT_ID, SORT_PRICE_ASC, SORT_PRICE_DESC, SORT_RATING_DESC};
    lua_getfield(state, 1, "sort");
    return static_value(env, CONSTANTS[luaL_checkoption(state, -1, NULL, NAMES)]);
}

static int query(lua_State *state) {
    JNIEnv *env = begin_call(state);
    jobject cursor = NULL;
    if (!lua_isnil(state, 2)) {
        cursor = construct(env, NEW_LONG, (jlong)lua_tointeger(state, 2));
    }
    jint size = (jint)lua_tointeger(state, 3);
    /* The port's text is never null: an empty one keeps every product. */
    jstring text = text_field(env, state, 1, "text");
    if (text == NULL) {
        text = (*env)->NewStringUTF(env, "");
    }
    jobject filters = construct(env, NEW_QUERY, text, text_field(env, state, 1, "category"),
                                price_bound(env, state, "min_price"), price_bound(env, state, "max_price"),
                                sort_of(env, state));
    return answered(env, state, call_port(env, state, PORT_QUERY, filters, cursor, size), push_summaries);
}

static int get(lua_State *state) {
    JNIEnv *env = begin_call(state);
    return answered(env, state, call_port(env, state, PORT_GET, (jlong)lua_tointeger(state, 1)), push_detail);
}

static int categories(lua_State *state) {
    JNIEnv *env = begin_call(state);
    return answered(env, state, call_port(env, state, PORT_CATEGORIES), push_names);
}

static int stats(lua_State *state) {
    JNIEnv *env = begin_call(state);
    return answered(env, state, call_port(env, state, PORT_STATS), push_stats);
}

static void push_port(JNIEnv *env, lua_State *state, jobject port) {
    static const luaL_Reg FUNCTIONS[] = {{"transaction", transaction}, {"upsert", upsert}, {"upsert_one", upsert_one},
                                         {"mark_missing_deleted", mark_missing_deleted}, {"query", query},
                                         {"get", get}, {"categories", categories}, {"stats", stats}, {NULL, NULL}};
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
        (*env)->ThrowNew(env, java_class(ILLEGAL_STATE), scb_last_error());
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
