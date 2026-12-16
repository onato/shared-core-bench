package bench.lua

import bench.fixtures.ProductFixtures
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

    @Test
    fun aNewCoreAsksForTheFirstPage() =
        withCore { core ->
            assertEquals(FetchRequest(1, "https://dummyjson.com/products?limit=20&skip=0"), core.nextFetch())
        }

    @Test
    fun ingestingAPageCountsItsProductsAndStoresTheValidOnes() =
        withCore { core ->
            val page = ProductFixtures.page(count = 3, seed = 7).decodeToString()
            val pageWithAnInvalidProduct = page.replaceFirst("\"stock\":5", "\"stock\":null").encodeToByteArray()

            val result = core.ingest(requestId = 1, status = 200, body = pageWithAnInvalidProduct)

            assertEquals(IngestResult.Ingested(accepted = 2, rejected = 1), result)
            assertEquals(StatsResult.Stats(productCount = 2, deletedCount = 0), core.stats())
        }

    @Test
    fun eachIngestErrorIsItsOwnResult() =
        withCore { core ->
            assertEquals(IngestResult.HttpStatus(503), core.ingest(1, 503, ByteArray(0)))
            assertEquals(IngestResult.UnknownRequest, core.ingest(99, 200, ByteArray(0)))
            assertEquals(IngestResult.InvalidJson, core.ingest(1, 200, "not json".encodeToByteArray()))
            assertEquals(IngestResult.NotAProductPage, core.ingest(1, 200, """{"users": []}""".encodeToByteArray()))
            breakDatabase()
            assertEquals(IngestResult.StorageFailed, core.ingest(1, 200, ProductFixtures.page(count = 1, seed = 7)))
        }

    @Test
    fun onceTheLastPageIsIngestedTheCoreAsksForNothing() =
        withCore { core ->
            core.ingest(requestId = 1, status = 200, body = ProductFixtures.page(count = 3, seed = 7))

            assertNull(core.nextFetch())
        }

    @Test
    fun afterARefreshTheCoreAsksForTheFirstPageAgainUnderANewId() =
        withCore { core ->
            core.ingest(1, 200, ProductFixtures.page(count = 20, seed = 7, skip = 0, total = 40))

            core.refresh()

            assertEquals(FetchRequest(3, "https://dummyjson.com/products?limit=20&skip=0"), core.nextFetch())
        }

    @Test
    fun statsOfABrokenDatabaseAreAStorageFailure() =
        withCore { core ->
            breakDatabase()

            assertEquals(StatsResult.StorageFailed, core.stats())
        }

    @Test
    fun pagesListTheStoredProductsInOrderWithACursorUntilTheLast() =
        withCore { core ->
            core.ingest(1, 200, products(product(id = 1), product(id = 2), product(id = 3)))

            assertEquals(PageResult.Page(listOf(summary(id = 1), summary(id = 2)), nextCursor = 2), core.page(null, 2))
            assertEquals(PageResult.Page(listOf(summary(id = 3)), nextCursor = null), core.page(2, 2))
        }

    @Test
    fun eachFilterAndEachSortReachesTheCore() =
        withCore { core ->
            core.ingest(
                requestId = 1,
                status = 200,
                body =
                    products(
                        product(id = 1, price = 10.0, rating = 4.0),
                        product(id = 2, title = "Phone", category = "phones", price = 30.0, rating = 3.0),
                        product(id = 3, price = 20.0, rating = 5.0),
                    ),
            )

            assertEquals(listOf(2L), core.ids(Filters(text = "phone")))
            assertEquals(listOf(1L, 3L), core.ids(Filters(category = "beauty")))
            assertEquals(listOf(2L, 3L), core.ids(Filters(minPrice = 18.0)))
            assertEquals(listOf(1L), core.ids(Filters(maxPrice = 9.0)))
            assertEquals(listOf(1L, 2L, 3L), core.ids(sort = Sort.Id))
            assertEquals(listOf(1L, 3L, 2L), core.ids(sort = Sort.PriceAsc))
            assertEquals(listOf(2L, 3L, 1L), core.ids(sort = Sort.PriceDesc))
            assertEquals(listOf(3L, 1L, 2L), core.ids(sort = Sort.RatingDesc))
        }

    @Test
    fun aPageOfSizeZeroIsTheInvalidSizeResult() =
        withCore { core ->
            assertEquals(PageResult.InvalidSize, core.page(null, 0))
        }

    @Test
    fun aTitleWithAnEmojiComesBackUnchangedAndASearchForTheEmojiFindsIt() =
        withCore { core ->
            core.ingest(1, 200, products(product(id = 1), product(id = 2, title = "Rosé 10 € 💄")))

            val found = core.page(null, 2, Filters(text = "💄")) as PageResult.Page

            assertEquals(listOf("Rosé 10 € 💄"), found.items.map { it.title })
        }

    @Test
    fun aPageOfABrokenDatabaseIsAStorageFailure() =
        withCore { core ->
            breakDatabase()

            assertEquals(PageResult.StorageFailed, core.page(null, 2))
        }

    @Test
    fun aDetailHoldsEveryFieldOfTheProduct() =
        withCore { core ->
            core.ingest(1, 200, products(product(id = 1)))

            val expected =
                ProductDetail(
                    id = 1,
                    title = "Mascara",
                    description = "Volume",
                    category = "beauty",
                    brand = "Essence",
                    price = 10.0,
                    discountPercentage = 10.0,
                    discountedPrice = 9.0,
                    rating = 4.5,
                    ratingBucket = RatingBucket.Excellent,
                    stock = 5,
                    stockStatus = StockStatus.LowStock,
                    thumbnail = "https://cdn/1.png",
                    tags = listOf("eyes"),
                )
            assertEquals(DetailResult.Found(expected), core.detail(1))
        }

    @Test
    fun aMissingBrandIsNull() =
        withCore { core ->
            core.ingest(1, 200, products(product(id = 1).replace("\"brand\":\"Essence\",", "")))

            assertNull(core.found(1).brand)
        }

    @Test
    fun eachRatingBucketAndEachStockStatusReachesKotlin() =
        withCore { core ->
            core.ingest(
                requestId = 1,
                status = 200,
                body =
                    products(
                        product(id = 1, rating = 4.5).replace("\"stock\":5", "\"stock\":10"),
                        product(id = 2, rating = 4.0),
                        product(id = 3, rating = 3.0).replace("\"stock\":5", "\"stock\":0"),
                        product(id = 4, rating = 2.0),
                    ),
            )

            assertEquals(
                listOf(RatingBucket.Excellent, RatingBucket.Good, RatingBucket.Fair, RatingBucket.Poor),
                listOf(1L, 2L, 3L, 4L).map { core.found(it).ratingBucket },
            )
            assertEquals(
                listOf(StockStatus.InStock, StockStatus.LowStock, StockStatus.OutOfStock),
                listOf(1L, 2L, 3L).map { core.found(it).stockStatus },
            )
        }

    @Test
    fun theDetailOfAnUnknownIdIsNull() =
        withCore { core ->
            assertNull(core.detail(99))
        }

    @Test
    fun categoriesAreTheStoredProductsCategoryNamesSorted() =
        withCore { core ->
            core.ingest(1, 200, products(product(id = 1, category = "phones"), product(id = 2), product(id = 3)))

            assertEquals(CategoriesResult.Categories(listOf("beauty", "phones")), core.categories())
        }

    @Test
    fun theDetailOfABrokenDatabaseIsAStorageFailure() =
        withCore { core ->
            breakDatabase()

            assertEquals(DetailResult.StorageFailed, core.detail(1))
        }

    @Test
    fun theCategoriesOfABrokenDatabaseAreAStorageFailure() =
        withCore { core ->
            breakDatabase()

            assertEquals(CategoriesResult.StorageFailed, core.categories())
        }

    private fun LuaCore.found(id: Long) = (detail(id) as DetailResult.Found).product

    private fun LuaCore.ids(
        filters: Filters = Filters(),
        sort: Sort = Sort.Id,
    ) = (page(null, 3, filters, sort) as PageResult.Page).items.map { it.id }

    private fun withCore(calls: (LuaCore) -> Unit) = LuaCore.open(coreDir, dbPath.path)!!.use(calls)

    /** Overwrites the open database behind the core's back, as a corrupted disk would. */
    private fun breakDatabase() = dbPath.writeText("not a database".repeat(1000))

    private fun products(vararg products: String) =
        """{"products":[${products.joinToString()}],"total":${products.size}}""".encodeToByteArray()

    private fun product(
        id: Long,
        title: String = "Mascara",
        category: String = "beauty",
        price: Double = 10.0,
        rating: Double = 4.5,
    ) = """{"id":$id,"title":"$title","description":"Volume","category":"$category","brand":"Essence",""" +
        """"price":$price,"discountPercentage":10.0,"rating":$rating,"stock":5,"thumbnail":"https://cdn/$id.png",""" +
        """"tags":["eyes"]}"""

    private fun summary(id: Long) = ProductSummary(id, "Mascara", 10.0, 9.0, 4.5, "https://cdn/$id.png")
}
