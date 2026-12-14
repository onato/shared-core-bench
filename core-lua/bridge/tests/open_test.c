#include <stdio.h>
#include <string.h>

#include "lauxlib.h"
#include "scb.h"

static int differs(const char *test, const char *actual, const char *expected) {
    if (actual != NULL && strcmp(actual, expected) == 0) {
        return 0;
    }
    fprintf(stderr, "%s: got \"%s\", expected \"%s\"\n", test, actual == NULL ? "(null)" : actual, expected);
    return 1;
}

static int the_core_loads_with_the_rockspecs_version(const char *core_dir, const char *version) {
    lua_State *state = scb_open(core_dir);
    if (state == NULL) {
        fprintf(stderr, "the core loads: scb_open(\"%s\") returned NULL\n", core_dir);
        return 1;
    }
    luaL_dostring(state, "return require('shared_core').version()");
    int failed = differs("the core loads", lua_tostring(state, -1), version);
    scb_close(state);
    return failed;
}

/* require's second result is where the module came from, but only when it loads it. */
static const char *WHERE_THE_C_MODULES_LOAD_FROM =
    "local sources = {}\n"
    "for _, module in ipairs({ 'cjson', 'cjson.safe', 'lsqlite3complete' }) do\n"
    "    package.loaded[module] = nil\n"
    "    local _, source = require(module)\n"
    "    sources[#sources + 1] = module .. ' ' .. source\n"
    "end\n"
    "return table.concat(sources, ', ')\n";

static int the_c_modules_load_from_preload(const char *core_dir) {
    lua_State *state = scb_open(core_dir);
    luaL_dostring(state, WHERE_THE_C_MODULES_LOAD_FROM);
    int failed = differs("the C modules", lua_tostring(state, -1),
                         "cjson :preload:, cjson.safe :preload:, lsqlite3complete :preload:");
    scb_close(state);
    return failed;
}

static int contains(const char *test, const char *actual, const char *expected) {
    if (actual != NULL && strstr(actual, expected) != NULL) {
        return 0;
    }
    fprintf(stderr, "%s: got \"%s\", expected it to contain \"%s\"\n", test, actual == NULL ? "(null)" : actual,
            expected);
    return 1;
}

typedef int (*comparison)(const char *test, const char *actual, const char *expected);

static int fails_to_open(const char *test, const char *cores, const char *core, comparison compare,
                         const char *reason) {
    char core_dir[1024];
    snprintf(core_dir, sizeof core_dir, "%s/%s", cores, core);
    lua_State *state = scb_open(core_dir);
    if (state != NULL) {
        fprintf(stderr, "%s: scb_open(\"%s\") returned a state\n", test, core_dir);
        scb_close(state);
        return 1;
    }
    return compare(test, scb_last_error(), reason);
}

int open_test_failures(const char *core_dir, const char *cores, const char *version) {
    return the_core_loads_with_the_rockspecs_version(core_dir, version) + the_c_modules_load_from_preload(core_dir) +
           fails_to_open("a directory without the core", cores, "missing", contains,
                         "module 'shared_core' not found") +
           fails_to_open("a core with a syntax error", cores, "syntax-error", contains,
                         "syntax-error/shared_core/init.lua:2: unexpected symbol near <eof>") +
           fails_to_open("a core that raises a value that is no string", cores, "raises", differs,
                         "the core refuses to load") +
           fails_to_open("a core that raises a value whose __tostring raises", cores, "raises-unprintable", differs,
                         "no message for this one");
}
