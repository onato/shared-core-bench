package bench.android.core

import bench.contract.ContractRunner
import bench.core.PortCalls
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.TestFactory
import java.io.File

internal val luaCoreDir = File(checkNotNull(System.getProperty("lua.core")) { "lua.core is not set" })

class LuaSharedCoreContractTest {
    @TestFactory
    fun contractCases(): List<DynamicTest> = cases { LuaSharedCore.open(luaCoreDir, it) }

    @TestFactory
    fun contractCasesOnTheAndroidPort(): List<DynamicTest> =
        cases { LuaSharedCore.onPort(luaCoreDir, it, PortCalls.BATCHED) }

    @TestFactory
    fun contractCasesOnTheChattyAndroidPort(): List<DynamicTest> =
        cases { LuaSharedCore.onPort(luaCoreDir, it, PortCalls.CHATTY) }

    /** Runs every case on the core [openAt] opens at a database path; null when it can't. */
    private fun cases(openAt: (String) -> LuaSharedCore?): List<DynamicTest> {
        val dir = File(checkNotNull(System.getProperty("contract.cases")) { "contract.cases is not set" })
        check(dir.isDirectory) { "no contract cases at $dir" }
        return ContractRunner.cases(dir, { open(openAt(it)) }) { SharedCoreContract(openAt(":memory:")!!) }
    }

    private fun open(core: LuaSharedCore?): JsonElement =
        when (core) {
            null -> JsonObject(mapOf("error" to JsonPrimitive("open-failed")))
            else -> TODO("no contract case opens a core yet")
        }
}
