package bench.benchmark

import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

private const val BYTES_PER_KB = 1024L
private val VM_HWM = Regex("""^VmHWM:\s+(\d+) kB$""", RegexOption.MULTILINE)

/**
 * The peak resident memory in a `/proc/<pid>/status`: since the process started, or since `5` was last written to
 * its `clear_refs`.
 */
fun peakResidentBytes(status: String): Long = VM_HWM.find(status)!!.groupValues[1].toLong() * BYTES_PER_KB

/** [peakBytes] for [workload] on this device, in the shape `scripts/bench_collect.py` reads from androidx.benchmark. */
fun peakMemoryReport(
    workload: String,
    peakBytes: Long,
): String {
    val build =
        JSONObject()
            .put("brand", Build.BRAND)
            .put("model", Build.MODEL)
            .put("fingerprint", Build.FINGERPRINT)
            .put("version", JSONObject().put("sdk", Build.VERSION.SDK_INT))
    val benchmark = JSONObject().put("name", workload).put("peakBytes", peakBytes)
    return JSONObject()
        .put("context", JSONObject().put("build", build))
        .put("benchmarks", JSONArray().put(benchmark))
        .toString()
}
