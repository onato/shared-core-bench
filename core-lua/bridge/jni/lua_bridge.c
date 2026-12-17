#include <jni.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "lauxlib.h"
#include "lua_bridge.h"
#include "scb.h"

static jclass classes[CLASS_COUNT];
static jmethodID methods[METHOD_COUNT];
static jfieldID fields[FIELD_COUNT];
static jstring utf8_name;

#define NAME(name, text) text,
static const char *const CLASS_NAMES[] = {JAVA_CLASSES(NAME)};
#undef NAME

typedef struct {
    enum JavaClass class;
    const char *name;
    const char *signature;
} Member;

#define METHOD(name, class, text, signature) {class, text, signature},
static const Member METHODS[] = {JAVA_METHODS(METHOD)};
#undef METHOD
#define FIELD(name, class, text) {class, text, NULL},
static const Member FIELDS[] = {JAVA_FIELDS(FIELD)};
#undef FIELD

/* FindClass here uses the loader of the class that loaded this library, so it finds the app's own types. */
JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void)reserved;
    JNIEnv *env;
    (*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_6);
    for (int i = 0; i < CLASS_COUNT; i++) {
        classes[i] = (*env)->NewGlobalRef(env, (*env)->FindClass(env, CLASS_NAMES[i]));
    }
    for (int i = 0; i < METHOD_COUNT; i++) {
        methods[i] = (*env)->GetMethodID(env, classes[METHODS[i].class], METHODS[i].name, METHODS[i].signature);
    }
    char signature[64];
    for (int i = 0; i < FIELD_COUNT; i++) {
        snprintf(signature, sizeof signature, "L%s;", CLASS_NAMES[FIELDS[i].class]);
        fields[i] = (*env)->GetStaticFieldID(env, classes[FIELDS[i].class], FIELDS[i].name, signature);
    }
    utf8_name = (*env)->NewGlobalRef(env, (*env)->NewStringUTF(env, "UTF-8"));
    return JNI_VERSION_1_6;
}

jmethodID java_method(enum JavaMethod method) {
    return methods[method];
}

jobject construct(JNIEnv *env, enum JavaMethod constructor, ...) {
    va_list arguments;
    va_start(arguments, constructor);
    jobject object = (*env)->NewObjectV(env, classes[METHODS[constructor].class], methods[constructor], arguments);
    va_end(arguments);
    return object;
}

jobject static_value(JNIEnv *env, enum JavaField field) {
    return (*env)->GetStaticObjectField(env, classes[FIELDS[field].class], fields[field]);
}

static const char OPENER[] =
    "return require('shared_core').open_core(..., { base_url = 'https://dummyjson.com/products', page_size = 20 })";

JNIEXPORT jlong JNICALL Java_bench_lua_LuaBridge_open(JNIEnv *env, jobject bridge, jstring core_dir, jstring db_path) {
    (void)bridge;
    const char *directory = (*env)->GetStringUTFChars(env, core_dir, NULL);
    lua_State *state = scb_open(directory);
    (*env)->ReleaseStringUTFChars(env, core_dir, directory);
    if (state == NULL) {
        (*env)->ThrowNew(env, classes[ILLEGAL_STATE], scb_last_error());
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

jdouble number_field(lua_State *state, int table, const char *field) {
    lua_getfield(state, table, field);
    return lua_tonumber(state, -1);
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

jobject new_object(JNIEnv *env, const char *type, const char *constructor, ...) {
    jclass class = (*env)->FindClass(env, type);
    va_list arguments;
    va_start(arguments, constructor);
    jobject object = (*env)->NewObjectV(env, class, (*env)->GetMethodID(env, class, "<init>", constructor), arguments);
    va_end(arguments);
    return object;
}

jstring text_field(JNIEnv *env, lua_State *state, int table, const char *field) {
    if (lua_getfield(state, table, field) == LUA_TNIL) {
        return NULL;
    }
    return text_element(env, state, -1);
}

jobject static_field(JNIEnv *env, lua_State *state, const char *type, const char *name) {
    jclass class = (*env)->FindClass(env, type);
    const char *signature = lua_pushfstring(state, "L%s;", type);
    return (*env)->GetStaticObjectField(env, class, (*env)->GetStaticFieldID(env, class, name, signature));
}

static jobject ingest_result(JNIEnv *env, lua_State *state) {
    static const char *const ERRORS[] = {"unknown-request", "invalid-json", "not-a-product-page", "storage-failed",
                                         NULL};
    static const enum JavaField INSTANCES[] = {UNKNOWN_REQUEST_INSTANCE, INVALID_JSON_INSTANCE,
                                               NOT_A_PRODUCT_PAGE_INSTANCE, INGEST_STORAGE_FAILED_INSTANCE};
    if (lua_getfield(state, 2, "error") == LUA_TNIL) {
        return construct(env, NEW_INGESTED, integer_field(state, "accepted"), integer_field(state, "rejected"));
    }
    if (strcmp(lua_tostring(state, -1), "http-status") == 0) {
        return construct(env, NEW_HTTP_STATUS, (jint)integer_field(state, "status"));
    }
    return static_value(env, INSTANCES[luaL_checkoption(state, -1, NULL, ERRORS)]);
}

jobject summary(JNIEnv *env, lua_State *state, int item) {
    lua_getfield(state, item, "id");
    jlong id = lua_tointeger(state, -1);
    return construct(env, NEW_SUMMARY, id, text_field(env, state, item, "title"), number_field(state, item, "price"),
                      number_field(state, item, "discounted_price"), number_field(state, item, "rating"),
                      text_field(env, state, item, "thumbnail"));
}

/* The list of what `read` makes of each element, at the index it is given, of the array on top of the stack. Each
   turn frees its stack slots and its JNI local references, so a long array exhausts neither. */
jobject list(JNIEnv *env, lua_State *state, jobject (*read)(JNIEnv *, lua_State *, int)) {
    int array = lua_gettop(state);
    jobject list = construct(env, NEW_ARRAY_LIST);
    lua_Integer length = (lua_Integer)lua_rawlen(state, array);
    for (lua_Integer i = 1; i <= length; i++) {
        (*env)->PushLocalFrame(env, 16);
        lua_rawgeti(state, array, i);
        (*env)->CallBooleanMethod(env, list, methods[ARRAY_LIST_ADD], read(env, state, array + 1));
        lua_settop(state, array);
        (*env)->PopLocalFrame(env, NULL);
    }
    return list;
}

static jobject page_result(JNIEnv *env, lua_State *state) {
    static const char *const ERRORS[] = {"invalid-page-size", "storage-failed", NULL};
    static const enum JavaField INSTANCES[] = {INVALID_SIZE_INSTANCE, PAGE_STORAGE_FAILED_INSTANCE};
    if (lua_getfield(state, 2, "error") != LUA_TNIL) {
        return static_value(env, INSTANCES[luaL_checkoption(state, -1, NULL, ERRORS)]);
    }
    jobject next_cursor = NULL;
    if (lua_getfield(state, 2, "next_cursor") != LUA_TNIL) {
        next_cursor = construct(env, NEW_LONG, (jlong)lua_tointeger(state, -1));
    }
    lua_getfield(state, 2, "items");
    return construct(env, NEW_PAGE, list(env, state, summary), next_cursor);
}

/* The text at `index`, decoded by Java: NewStringUTF takes modified UTF-8, which has no 4-byte form for an emoji. */
jobject text_element(JNIEnv *env, lua_State *state, int index) {
    size_t length;
    const char *utf8 = lua_tolstring(state, index, &length);
    jbyteArray bytes = (*env)->NewByteArray(env, (jsize)length);
    (*env)->SetByteArrayRegion(env, bytes, 0, (jsize)length, (const jbyte *)utf8);
    return construct(env, NEW_STRING, bytes, utf8_name);
}

/* The Kotlin enum constant at the place in `constants` that the field's value has in `names`. */
static jobject enum_field(JNIEnv *env, lua_State *state, const char *field, const char *const names[],
                          const enum JavaField constants[]) {
    lua_getfield(state, 2, field);
    return static_value(env, constants[luaL_checkoption(state, -1, NULL, names)]);
}

static jobject rating_bucket(JNIEnv *env, lua_State *state) {
    static const char *const NAMES[] = {"excellent", "good", "fair", "poor", NULL};
    static const enum JavaField CONSTANTS[] = {EXCELLENT, GOOD, FAIR, POOR};
    return enum_field(env, state, "rating_bucket", NAMES, CONSTANTS);
}

static jobject stock_status(JNIEnv *env, lua_State *state) {
    static const char *const NAMES[] = {"in-stock", "low-stock", "out-of-stock", NULL};
    static const enum JavaField CONSTANTS[] = {IN_STOCK, LOW_STOCK, OUT_OF_STOCK};
    return enum_field(env, state, "stock_status", NAMES, CONSTANTS);
}

static jobject detail_result(JNIEnv *env, lua_State *state) {
    /* The core has no other error than "storage-failed". */
    if (lua_getfield(state, 2, "error") != LUA_TNIL) {
        return static_value(env, DETAIL_STORAGE_FAILED_INSTANCE);
    }
    /* Past the 20 stack slots and 16 local references that Lua and JNI promise: every field leaves some behind. */
    lua_checkstack(state, 40);
    (*env)->EnsureLocalCapacity(env, 64);
    lua_getfield(state, 2, "tags");
    jobject tags = list(env, state, text_element);
    jobject product = construct(
        env, NEW_DETAIL,
        integer_field(state, "id"), text_field(env, state, 2, "title"), text_field(env, state, 2, "description"),
        text_field(env, state, 2, "category"), text_field(env, state, 2, "brand"), number_field(state, 2, "price"),
        number_field(state, 2, "discount_percentage"), number_field(state, 2, "discounted_price"),
        number_field(state, 2, "rating"), rating_bucket(env, state),
        integer_field(state, "stock"), stock_status(env, state),
        text_field(env, state, 2, "thumbnail"), tags);
    return construct(env, NEW_FOUND, product);
}

static jobject categories_result(JNIEnv *env, lua_State *state) {
    /* The core has no other error than "storage-failed". */
    if (lua_getfield(state, 2, "error") != LUA_TNIL) {
        return static_value(env, CATEGORIES_STORAGE_FAILED_INSTANCE);
    }
    lua_settop(state, 2);
    return construct(env, NEW_CATEGORIES, list(env, state, text_element));
}

static jobject stats_result(JNIEnv *env, lua_State *state) {
    /* The core has no other error than "storage-failed". */
    if (lua_getfield(state, 2, "error") != LUA_TNIL) {
        return static_value(env, STATS_STORAGE_FAILED_INSTANCE);
    }
    return construct(env, NEW_STATS, integer_field(state, "product_count"), integer_field(state, "deleted_count"));
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBridge_nextFetch(JNIEnv *env, jobject bridge, jlong address) {
    (void)bridge;
    lua_State *state = push_method(address, "next_fetch");
    lua_call(state, 1, 1);
    jobject request = NULL;
    if (!lua_isnil(state, 2)) {
        request = construct(env, NEW_FETCH_REQUEST, integer_field(state, "request_id"), ascii_field(env, state, "url"));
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
    push_bytes(env, state, body);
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

void push_bytes(JNIEnv *env, lua_State *state, jbyteArray array) {
    jbyte *bytes = (*env)->GetByteArrayElements(env, array, NULL);
    lua_pushlstring(state, (const char *)bytes, (size_t)(*env)->GetArrayLength(env, array));
    (*env)->ReleaseByteArrayElements(env, array, bytes, JNI_ABORT);
}

/* Each sets a field of the `filters` table on top of the stack; a null filter stays out of it. */

static void set_text_filter(JNIEnv *env, lua_State *state, const char *field, jbyteArray text) {
    if (text != NULL) {
        push_bytes(env, state, text);
        lua_setfield(state, -2, field);
    }
}

static void set_price_filter(JNIEnv *env, lua_State *state, const char *field, jobject price) {
    if (price != NULL) {
        lua_pushnumber(state, (*env)->CallDoubleMethod(env, price, methods[DOUBLE_VALUE]));
        lua_setfield(state, -2, field);
    }
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBridge_page(JNIEnv *env, jobject bridge, jlong address, jobject cursor,
                                                        jint size, jbyteArray text, jbyteArray category,
                                                        jobject min_price, jobject max_price, jbyteArray sort) {
    (void)bridge;
    lua_State *state = push_method(address, "page");
    if (cursor == NULL) {
        lua_pushnil(state);
    } else {
        lua_pushinteger(state, (*env)->CallLongMethod(env, cursor, methods[LONG_VALUE]));
    }
    lua_pushinteger(state, size);
    lua_createtable(state, 0, 4);
    set_text_filter(env, state, "text", text);
    set_text_filter(env, state, "category", category);
    set_price_filter(env, state, "min_price", min_price);
    set_price_filter(env, state, "max_price", max_price);
    push_bytes(env, state, sort);
    lua_call(state, 5, 1);
    jobject result = page_result(env, state);
    lua_settop(state, 1);
    return result;
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBridge_detail(JNIEnv *env, jobject bridge, jlong address, jlong id) {
    (void)bridge;
    lua_State *state = push_method(address, "detail");
    lua_pushinteger(state, id);
    lua_call(state, 2, 1);
    jobject result = lua_isnil(state, 2) ? NULL : detail_result(env, state);
    lua_settop(state, 1);
    return result;
}

JNIEXPORT jobject JNICALL Java_bench_lua_LuaBridge_categories(JNIEnv *env, jobject bridge, jlong address) {
    (void)bridge;
    lua_State *state = push_method(address, "categories");
    lua_call(state, 1, 1);
    jobject result = categories_result(env, state);
    lua_settop(state, 1);
    return result;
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
