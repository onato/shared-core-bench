#ifndef SCB_H
#define SCB_H

#include "lua.h"

const char *scb_version(void);

/* A state with the standard libraries, the core's C modules preloaded and `shared_core` loaded from core_dir;
   NULL when the core fails to load, and then scb_last_error() is Lua's message. */
lua_State *scb_open(const char *core_dir);
const char *scb_last_error(void);
void scb_close(lua_State *state);

#endif
