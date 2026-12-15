package bench.lua

import org.junit.Assert.assertEquals
import org.junit.Test

class LuaBridgeTest {
    @Test
    fun theBridgeAnswersItsVersionThroughJni() {
        assertEquals("dev-1", LuaBridge.version())
    }
}
