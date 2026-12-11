package bench.core

import bench.contract.ContractRunner
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.TestFactory
import java.io.File

class KmpContractTest {
    private val config = CoreConfig(dbPath = ":memory:")

    @TestFactory
    fun contractCases(): List<DynamicTest> = cases { (Core.create(config, JdbcDrivers) as CoreOpenResult.Opened).core }

    @TestFactory
    fun contractCasesOnTheStoragePort(): List<DynamicTest> = cases { Core.create(config, jdbcTestPort(config.dbPath)) }

    @TestFactory
    fun contractCasesOnTheChattyStoragePort(): List<DynamicTest> =
        cases { Core.create(config, jdbcTestPort(config.dbPath), PortCalls.CHATTY) }

    private fun cases(core: () -> Core): List<DynamicTest> {
        val dir = File(System.getProperty("contract.cases"))
        check(dir.isDirectory) { "no contract cases at $dir" }
        return ContractRunner.cases(dir, ::open) { KmpContractCore(core()) }
    }

    private fun open(dbPath: String): JsonElement =
        when (Core.create(config.copy(dbPath = dbPath), JdbcDrivers)) {
            is CoreOpenResult.Opened -> TODO("no contract case opens a core yet")
            CoreOpenResult.OpenFailed -> JsonObject(mapOf("error" to JsonPrimitive("open-failed")))
        }
}
