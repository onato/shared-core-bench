package bench.lua

import bench.core.StorageResult

/**
 * The block Lua passed to the port's `transaction`, at stack index 1 of the `lua_State` at [state]. The C function
 * behind `transaction` makes one for each call; it is valid until that call returns.
 */
internal class LuaBlock(
    private val state: Long,
) : () -> StorageResult<Unit> {
    override fun invoke(): StorageResult<Unit> = run(state)

    private external fun run(state: Long): StorageResult<Unit>
}
