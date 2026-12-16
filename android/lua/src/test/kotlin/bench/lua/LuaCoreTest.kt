package bench.lua

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

internal val coreDir = File(checkNotNull(System.getProperty("lua.core")) { "lua.core is not set" })

class LuaCoreTest {
    private val dbPath = Files.createTempDirectory("lua-core").resolve("products.db").toFile()

    @Test
    fun aCoreOpensItsDatabaseAndCloses() {
        LuaCore.open(coreDir, dbPath.path)!!.close()

        assertTrue("no database at $dbPath", dbPath.exists())
    }

    @Test
    fun aDatabaseThatCannotBeOpenedIsNull() {
        assertNull(LuaCore.open(coreDir, dbPath.resolve("no-such-directory/products.db").path))
    }

    @Test
    fun aDirectoryWithoutTheCoreThrowsWithLuasMessage() {
        val emptyDir = Files.createTempDirectory("no-core").toFile()

        val error = assertThrows(IllegalStateException::class.java) { LuaCore.open(emptyDir, dbPath.path) }

        assertEquals("module 'shared_core' not found:", error.message!!.lines().first())
    }
}
