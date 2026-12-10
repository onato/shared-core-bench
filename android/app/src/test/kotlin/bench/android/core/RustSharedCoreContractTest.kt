package bench.android.core

import bench.contract.ContractRunner
import bench.rust.Core
import bench.rust.CoreConfig
import bench.rust.OpenResult
import bench.rust.PortCalls
import bench.rust.RustStoragePort
import bench.rust.openCore
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.TestFactory
import java.io.File

class RustSharedCoreContractTest {
    private val config = CoreConfig(baseUrl = "https://dummyjson.com/products", pageSize = 20uL)

    @TestFactory
    fun contractCases(): List<DynamicTest> = cases { (openCore(":memory:", config) as OpenResult.Opened).core }

    @TestFactory
    fun contractCasesOnTheAndroidPort(): List<DynamicTest> = cases { onTheAndroidPort(PortCalls.BATCHED) }

    @TestFactory
    fun contractCasesOnTheChattyAndroidPort(): List<DynamicTest> = cases { onTheAndroidPort(PortCalls.CHATTY) }

    private fun onTheAndroidPort(calls: PortCalls) =
        Core.withPort(config, RustStoragePort(SqliteStoragePort.open(":memory:")), calls)

    private fun cases(core: () -> Core): List<DynamicTest> {
        val dir = File(checkNotNull(System.getProperty("contract.cases")) { "contract.cases is not set" })
        check(dir.isDirectory) { "no contract cases at $dir" }
        return ContractRunner.cases(dir, {
            TODO("#568: open a core at the path")
        }) { SharedCoreContract(RustSharedCore(core())) }
    }
}
