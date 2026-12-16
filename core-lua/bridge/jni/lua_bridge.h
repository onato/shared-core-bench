#ifndef LUA_BRIDGE_H
#define LUA_BRIDGE_H

#include <jni.h>

#include "lua.h"

/* What lua_bridge.c and storage_port.c share to turn Lua values into Java ones and back. */

jdouble number_field(lua_State *state, int table, const char *field);
jstring text_field(JNIEnv *env, lua_State *state, int table, const char *field);
jstring text_element(JNIEnv *env, lua_State *state, int index);
jobject list(JNIEnv *env, lua_State *state, jobject (*read)(JNIEnv *, lua_State *, int));
jobject new_object(JNIEnv *env, const char *type, const char *constructor, ...);
void push_bytes(JNIEnv *env, lua_State *state, jbyteArray array);

#endif
