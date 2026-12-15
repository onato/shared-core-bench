#include "scb.h"

#include <stdio.h>

#include "lauxlib.h"
#include "lualib.h"

/* Neither lua-cjson nor lsqlite3 ships a header. */
int luaopen_cjson(lua_State *state);
int luaopen_cjson_safe(lua_State *state);
int luaopen_lsqlite3(lua_State *state);

static char last_error[1024];

const char *scb_version(void) {
    return "dev-1";
}

static void preload(lua_State *state, const char *module, lua_CFunction open) {
    lua_pushcfunction(state, open);
    lua_setfield(state, -2, module);
}

/* As the message handler of lua_pcall, so that a __tostring that raises is an error status and not a panic. */
static int message_of_error(lua_State *state) {
    luaL_tolstring(state, 1, NULL);
    return 1;
}

lua_State *scb_open(const char *core_dir) {
    lua_State *state = luaL_newstate();
    luaL_openlibs(state);
    lua_getglobal(state, "package");
    lua_pushfstring(state, "%s/?.lua;%s/?/init.lua", core_dir, core_dir);
    lua_setfield(state, -2, "path");
    lua_getfield(state, -1, "preload");
    preload(state, "cjson", luaopen_cjson);
    preload(state, "cjson.safe", luaopen_cjson_safe);
    preload(state, "lsqlite3complete", luaopen_lsqlite3);
    lua_settop(state, 0);
    lua_pushcfunction(state, message_of_error);
    lua_getglobal(state, "require");
    lua_pushliteral(state, "shared_core");
    if (lua_pcall(state, 1, 0, 1) != LUA_OK) {
        snprintf(last_error, sizeof last_error, "%s", lua_tostring(state, -1));
        lua_close(state);
        return NULL;
    }
    lua_settop(state, 0);
    return state;
}

const char *scb_last_error(void) {
    return last_error;
}

void scb_close(lua_State *state) {
    lua_close(state);
}
