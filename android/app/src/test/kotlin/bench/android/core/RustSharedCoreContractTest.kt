package bench.android.core

import bench.contract.ContractRunner
import bench.rust.CoreConfig
import bench.rust.OpenResult
import bench.rust.openCore
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.TestFactory
import java.io.File

class RustSharedCoreContractTest {
    private val config = CoreConfig(baseUrl = "https://dummyjson.com/products", pageSize = 20uL)

    @TestFactory
    fun contractCases(): List<DynamicTest> {
        val dir = File(checkNotNull(System.getProperty("contract.cases")) { "contract.cases is not set" })
        check(dir.isDirectory) { "no contract cases at $dir" }
        return ContractRunner.cases(dir) {
            SharedCoreContract(RustSharedCore((openCore(":memory:", config) as OpenResult.Opened).core))
        }
    }
}
