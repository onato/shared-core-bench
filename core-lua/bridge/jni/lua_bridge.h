#ifndef LUA_BRIDGE_H
#define LUA_BRIDGE_H

#include <jni.h>

#include "lua.h"

/* What the C files of this folder share to turn Lua values into Java ones and back. */

jdouble number_field(lua_State *state, int table, const char *field);
jstring text_field(JNIEnv *env, lua_State *state, int table, const char *field);
jstring text_element(JNIEnv *env, lua_State *state, int index);
jobject summary(JNIEnv *env, lua_State *state, int item);
jobject list(JNIEnv *env, lua_State *state, jobject (*read)(JNIEnv *, lua_State *, int));
/* The static field `name` of `type`, whose own type is `type` too. Leaves one value on the stack and can raise. */
jobject static_field(JNIEnv *env, lua_State *state, const char *type, const char *name);
jobject new_object(JNIEnv *env, const char *type, const char *constructor, ...);
void push_bytes(JNIEnv *env, lua_State *state, jbyteArray array);

#endif
