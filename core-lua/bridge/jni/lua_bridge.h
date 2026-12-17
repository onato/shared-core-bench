#ifndef LUA_BRIDGE_H
#define LUA_BRIDGE_H

#include <jni.h>

#include "lua.h"

/* What the C files of this folder share to turn Lua values into Java ones and back. */

/* The Java classes, methods and static fields the bridge uses, which JNI_OnLoad looks up once. A name that doesn't
   resolve fails every test that loads the library. */

#define JAVA_CLASSES(X) \
    X(ILLEGAL_STATE, "java/lang/IllegalStateException") \
    X(STRING, "java/lang/String") \
    X(LONG, "java/lang/Long") \
    X(DOUBLE, "java/lang/Double") \
    X(ARRAY_LIST, "java/util/ArrayList") \
    X(FETCH_REQUEST, "bench/lua/FetchRequest") \
    X(INGESTED, "bench/lua/IngestResult$Ingested") \
    X(HTTP_STATUS, "bench/lua/IngestResult$HttpStatus") \
    X(UNKNOWN_REQUEST, "bench/lua/IngestResult$UnknownRequest") \
    X(INVALID_JSON, "bench/lua/IngestResult$InvalidJson") \
    X(NOT_A_PRODUCT_PAGE, "bench/lua/IngestResult$NotAProductPage") \
    X(INGEST_STORAGE_FAILED, "bench/lua/IngestResult$StorageFailed") \
    X(SUMMARY, "bench/lua/ProductSummary") \
    X(PAGE, "bench/lua/PageResult$Page") \
    X(INVALID_SIZE, "bench/lua/PageResult$InvalidSize") \
    X(PAGE_STORAGE_FAILED, "bench/lua/PageResult$StorageFailed") \
    X(RATING_BUCKET, "bench/lua/RatingBucket") \
    X(STOCK_STATUS, "bench/lua/StockStatus") \
    X(DETAIL, "bench/lua/ProductDetail") \
    X(FOUND, "bench/lua/DetailResult$Found") \
    X(DETAIL_STORAGE_FAILED, "bench/lua/DetailResult$StorageFailed") \
    X(CATEGORIES, "bench/lua/CategoriesResult$Categories") \
    X(CATEGORIES_STORAGE_FAILED, "bench/lua/CategoriesResult$StorageFailed") \
    X(STATS, "bench/lua/StatsResult$Stats") \
    X(STATS_STORAGE_FAILED, "bench/lua/StatsResult$StorageFailed") \
    X(BOUNDARY_CALLBACK, "bench/lua/BoundaryCallback") \
    X(DECODED, "bench/core/IngestResult$Decoded") \
    X(OBJECT, "java/lang/Object") \
    X(LIST, "java/util/List") \
    X(UNIT, "kotlin/Unit") \
    X(LUA_BLOCK, "bench/lua/LuaBlock") \
    X(STORAGE_PORT, "bench/core/StoragePort") \
    X(STORED, "bench/core/Stored") \
    X(STORAGE_ERROR, "bench/core/StorageError") \
    X(CORE_SUMMARY, "bench/core/ProductSummary") \
    X(CORE_DETAIL, "bench/core/ProductDetail") \
    X(CORE_STATS, "bench/core/CoreStats") \
    X(QUERY, "bench/core/Query") \
    X(SORT, "bench/core/Sort")

#define TEXT "Ljava/lang/String;"
#define RESULT "Lbench/core/StorageResult;"

/* `NEW_<class>` is a constructor; `<class>_<method>` is a method of that class. */
#define JAVA_METHODS(X) \
    X(NEW_STRING, STRING, "<init>", "([B" TEXT ")V") \
    X(NEW_LONG, LONG, "<init>", "(J)V") \
    X(LONG_VALUE, LONG, "longValue", "()J") \
    X(DOUBLE_VALUE, DOUBLE, "doubleValue", "()D") \
    X(NEW_ARRAY_LIST, ARRAY_LIST, "<init>", "()V") \
    X(ARRAY_LIST_ADD, ARRAY_LIST, "add", "(Ljava/lang/Object;)Z") \
    X(NEW_FETCH_REQUEST, FETCH_REQUEST, "<init>", "(J" TEXT ")V") \
    X(NEW_INGESTED, INGESTED, "<init>", "(JJ)V") \
    X(NEW_HTTP_STATUS, HTTP_STATUS, "<init>", "(I)V") \
    X(NEW_SUMMARY, SUMMARY, "<init>", "(J" TEXT "DDD" TEXT ")V") \
    X(NEW_PAGE, PAGE, "<init>", "(Ljava/util/List;Ljava/lang/Long;)V") \
    X(NEW_DETAIL, DETAIL, "<init>", \
      "(J" TEXT TEXT TEXT TEXT "DDDDLbench/lua/RatingBucket;JLbench/lua/StockStatus;" TEXT "Ljava/util/List;)V") \
    X(NEW_FOUND, FOUND, "<init>", "(Lbench/lua/ProductDetail;)V") \
    X(NEW_CATEGORIES, CATEGORIES, "<init>", "(Ljava/util/List;)V") \
    X(NEW_STATS, STATS, "<init>", "(JJ)V") \
    X(BOUNDARY_CALLBACK_ON_CALL, BOUNDARY_CALLBACK, "onCall", "(I)V") \
    X(NEW_DECODED, DECODED, "<init>", "(II)V") \
    X(NEW_DOUBLE, DOUBLE, "<init>", "(D)V") \
    X(STRING_GET_BYTES, STRING, "getBytes", "(" TEXT ")[B") \
    X(OBJECT_TO_STRING, OBJECT, "toString", "()" TEXT) \
    X(LIST_GET, LIST, "get", "(I)Ljava/lang/Object;") \
    X(LIST_SIZE, LIST, "size", "()I") \
    X(NEW_LUA_BLOCK, LUA_BLOCK, "<init>", "(J)V") \
    X(PORT_TRANSACTION, STORAGE_PORT, "transaction", "(Lkotlin/jvm/functions/Function0;)" RESULT) \
    X(PORT_UPSERT, STORAGE_PORT, "upsert", "(Ljava/util/List;J)" RESULT) \
    X(PORT_UPSERT_ONE, STORAGE_PORT, "upsertOne", "(Lbench/core/ProductDetail;J)" RESULT) \
    X(PORT_MARK_MISSING_DELETED, STORAGE_PORT, "markMissingDeleted", "(J)" RESULT) \
    X(PORT_QUERY, STORAGE_PORT, "query", "(Lbench/core/Query;Ljava/lang/Long;I)" RESULT) \
    X(PORT_GET, STORAGE_PORT, "get", "(J)" RESULT) \
    X(PORT_CATEGORIES, STORAGE_PORT, "categories", "()" RESULT) \
    X(PORT_STATS, STORAGE_PORT, "stats", "()" RESULT) \
    X(NEW_STORED, STORED, "<init>", "(Ljava/lang/Object;)V") \
    X(STORED_GET_VALUE, STORED, "getValue", "()Ljava/lang/Object;") \
    X(NEW_STORAGE_ERROR, STORAGE_ERROR, "<init>", "(" TEXT ")V") \
    X(STORAGE_ERROR_GET_MESSAGE, STORAGE_ERROR, "getMessage", "()" TEXT) \
    X(CORE_SUMMARY_GET_ID, CORE_SUMMARY, "getId", "()J") \
    X(CORE_SUMMARY_GET_TITLE, CORE_SUMMARY, "getTitle", "()" TEXT) \
    X(CORE_SUMMARY_GET_PRICE, CORE_SUMMARY, "getPrice", "()D") \
    X(CORE_SUMMARY_GET_DISCOUNTED_PRICE, CORE_SUMMARY, "getDiscountedPrice", "()D") \
    X(CORE_SUMMARY_GET_RATING, CORE_SUMMARY, "getRating", "()D") \
    X(CORE_SUMMARY_GET_THUMBNAIL, CORE_SUMMARY, "getThumbnail", "()" TEXT) \
    X(NEW_CORE_DETAIL, CORE_DETAIL, "<init>", "(J" TEXT TEXT TEXT TEXT "DDDJ" TEXT "Ljava/util/List;)V") \
    X(CORE_DETAIL_GET_ID, CORE_DETAIL, "getId", "()J") \
    X(CORE_DETAIL_GET_TITLE, CORE_DETAIL, "getTitle", "()" TEXT) \
    X(CORE_DETAIL_GET_DESCRIPTION, CORE_DETAIL, "getDescription", "()" TEXT) \
    X(CORE_DETAIL_GET_CATEGORY, CORE_DETAIL, "getCategory", "()" TEXT) \
    X(CORE_DETAIL_GET_BRAND, CORE_DETAIL, "getBrand", "()" TEXT) \
    X(CORE_DETAIL_GET_PRICE, CORE_DETAIL, "getPrice", "()D") \
    X(CORE_DETAIL_GET_DISCOUNT_PERCENTAGE, CORE_DETAIL, "getDiscountPercentage", "()D") \
    X(CORE_DETAIL_GET_DISCOUNTED_PRICE, CORE_DETAIL, "getDiscountedPrice", "()D") \
    X(CORE_DETAIL_GET_RATING, CORE_DETAIL, "getRating", "()D") \
    X(CORE_DETAIL_GET_STOCK, CORE_DETAIL, "getStock", "()J") \
    X(CORE_DETAIL_GET_THUMBNAIL, CORE_DETAIL, "getThumbnail", "()" TEXT) \
    X(CORE_DETAIL_GET_TAGS, CORE_DETAIL, "getTags", "()Ljava/util/List;") \
    X(CORE_STATS_GET_PRODUCT_COUNT, CORE_STATS, "getProductCount", "()J") \
    X(CORE_STATS_GET_DELETED_COUNT, CORE_STATS, "getDeletedCount", "()J") \
    X(NEW_QUERY, QUERY, "<init>", "(" TEXT TEXT "Ljava/lang/Double;Ljava/lang/Double;Lbench/core/Sort;)V")

/* Static fields whose own type is their class: a Kotlin `object`'s INSTANCE, or an enum's constant. */
#define JAVA_FIELDS(X) \
    X(UNKNOWN_REQUEST_INSTANCE, UNKNOWN_REQUEST, "INSTANCE") \
    X(INVALID_JSON_INSTANCE, INVALID_JSON, "INSTANCE") \
    X(NOT_A_PRODUCT_PAGE_INSTANCE, NOT_A_PRODUCT_PAGE, "INSTANCE") \
    X(INGEST_STORAGE_FAILED_INSTANCE, INGEST_STORAGE_FAILED, "INSTANCE") \
    X(INVALID_SIZE_INSTANCE, INVALID_SIZE, "INSTANCE") \
    X(PAGE_STORAGE_FAILED_INSTANCE, PAGE_STORAGE_FAILED, "INSTANCE") \
    X(DETAIL_STORAGE_FAILED_INSTANCE, DETAIL_STORAGE_FAILED, "INSTANCE") \
    X(CATEGORIES_STORAGE_FAILED_INSTANCE, CATEGORIES_STORAGE_FAILED, "INSTANCE") \
    X(STATS_STORAGE_FAILED_INSTANCE, STATS_STORAGE_FAILED, "INSTANCE") \
    X(EXCELLENT, RATING_BUCKET, "Excellent") \
    X(GOOD, RATING_BUCKET, "Good") \
    X(FAIR, RATING_BUCKET, "Fair") \
    X(POOR, RATING_BUCKET, "Poor") \
    X(IN_STOCK, STOCK_STATUS, "InStock") \
    X(LOW_STOCK, STOCK_STATUS, "LowStock") \
    X(OUT_OF_STOCK, STOCK_STATUS, "OutOfStock") \
    X(UNIT_INSTANCE, UNIT, "INSTANCE") \
    X(SORT_ID, SORT, "Id") \
    X(SORT_PRICE_ASC, SORT, "PriceAsc") \
    X(SORT_PRICE_DESC, SORT, "PriceDesc") \
    X(SORT_RATING_DESC, SORT, "RatingDesc")

#define FIRST(name, ...) name,
enum JavaClass { JAVA_CLASSES(FIRST) CLASS_COUNT };
enum JavaMethod { JAVA_METHODS(FIRST) METHOD_COUNT };
enum JavaField { JAVA_FIELDS(FIRST) FIELD_COUNT };
#undef FIRST

jclass java_class(enum JavaClass class);
jmethodID java_method(enum JavaMethod method);
/* The charset name `String(byte[], String)` and `getBytes(String)` take. */
jstring utf8(void);
jobject construct(JNIEnv *env, enum JavaMethod constructor, ...);
jobject static_value(JNIEnv *env, enum JavaField field);

jdouble number_field(lua_State *state, int table, const char *field);
jstring text_field(JNIEnv *env, lua_State *state, int table, const char *field);
jstring text_element(JNIEnv *env, lua_State *state, int index);
jobject summary(JNIEnv *env, lua_State *state, int item);
jobject list(JNIEnv *env, lua_State *state, jobject (*read)(JNIEnv *, lua_State *, int));
void push_bytes(JNIEnv *env, lua_State *state, jbyteArray array);

#endif
