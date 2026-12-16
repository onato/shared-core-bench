package bench.benchmark

import androidx.test.platform.app.InstrumentationRegistry
import bench.core.PortCalls
import java.io.File
import bench.rust.PortCalls as RustPortCalls

/** The cores `make bench` names in the `core` and `storage` instrumentation arguments. */
fun benchCores(): FreshCores {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val portPath = File(context.filesDir, "port-benchmark.db").path
    val rustDir = File(context.filesDir, "rust-benchmark")
    val storage = InstrumentationRegistry.getArguments().getString("storage", "embedded")
    return when (benchCore() to storage) {
        CoreName.KMP to "embedded" -> EmbeddedCores(context)
        CoreName.KMP to "batched" -> PortCores(portPath, PortCalls.BATCHED)
        CoreName.KMP to "chatty" -> PortCores(portPath, PortCalls.CHATTY)
        CoreName.RUST to "embedded" -> RustEmbeddedCores(rustDir)
        CoreName.RUST to "batched" -> RustPortCores(rustDir, RustPortCalls.BATCHED)
        CoreName.RUST to "chatty" -> RustPortCores(rustDir, RustPortCalls.CHATTY)
        else -> error("unknown storage variant: $storage")
    }
}

/** A core the benchmarks can run on, by the name `make bench` passes as the `core` instrumentation argument. */
enum class CoreName { KMP, RUST, LUA }

fun benchCore(): CoreName {
    val name = InstrumentationRegistry.getArguments().getString("core", "kmp")
    return CoreName.entries.find { it.name.lowercase() == name } ?: error("unknown core: $name")
}
