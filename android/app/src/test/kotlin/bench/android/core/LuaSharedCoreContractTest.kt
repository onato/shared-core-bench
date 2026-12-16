package bench.android.core

import bench.contract.ContractRunner
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.TestFactory
import java.io.File

internal val luaCoreDir = File(checkNotNull(System.getProperty("lua.core")) { "lua.core is not set" })

class LuaSharedCoreContractTest {
    @TestFactory
    fun contractCases(): List<DynamicTest> {
        val dir = File(checkNotNull(System.getProperty("contract.cases")) { "contract.cases is not set" })
        check(dir.isDirectory) { "no contract cases at $dir" }
        return ContractRunner.cases(dir, ::open) { SharedCoreContract(LuaSharedCore.open(luaCoreDir, ":memory:")!!) }
    }

    private fun open(dbPath: String): JsonElement =
        when (LuaSharedCore.open(luaCoreDir, dbPath)) {
            null -> JsonObject(mapOf("error" to JsonPrimitive("open-failed")))
            else -> TODO("no contract case opens a core yet")
        }
}
