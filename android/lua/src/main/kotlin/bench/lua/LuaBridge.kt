package bench.lua

/** The Lua core's C bridge; its native side is `core-lua/bridge/jni`. */
object LuaBridge {
    init {
        System.loadLibrary("shared_core_lua")
    }

    external fun version(): String
}
