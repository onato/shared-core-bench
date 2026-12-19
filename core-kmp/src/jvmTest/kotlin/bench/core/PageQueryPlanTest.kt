package bench.core

import app.cash.sqldelight.db.QueryResult
import app.cash.sqldelight.db.SqlCursor
import app.cash.sqldelight.db.SqlDriver
import app.cash.sqldelight.db.SqlPreparedStatement
import bench.core.db.ProductDatabase
import kotlin.test.Test
import kotlin.test.assertEquals

class PageQueryPlanTest {
    @Test
    fun aPageByIdReadsThePrimaryKeyInOrderWithoutSorting() {
        val driver = ExplainingDriver(JdbcDrivers.open(":memory:"))

        EmbeddedStorage(ProductDatabase(driver)).query(Query(sort = Sort.Id), cursor = 20, size = 20)

        assertEquals(listOf("SCAN product"), driver.plan)
    }
}

/** Runs each query on [driver] and records the steps SQLite plans for it. */
private class ExplainingDriver(
    private val driver: SqlDriver,
) : SqlDriver by driver {
    val plan = mutableListOf<String>()

    override fun <R> executeQuery(
        identifier: Int?,
        sql: String,
        mapper: (SqlCursor) -> QueryResult<R>,
        parameters: Int,
        binders: (SqlPreparedStatement.() -> Unit)?,
    ): QueryResult<R> {
        driver.executeQuery(null, "EXPLAIN QUERY PLAN $sql", ::recordSteps, parameters, binders)
        return driver.executeQuery(identifier, sql, mapper, parameters, binders)
    }

    private fun recordSteps(cursor: SqlCursor): QueryResult<Unit> {
        while (cursor.next().value) plan += cursor.getString(DETAIL_COLUMN).orEmpty()
        return QueryResult.Unit
    }

    private companion object {
        const val DETAIL_COLUMN = 3
    }
}
