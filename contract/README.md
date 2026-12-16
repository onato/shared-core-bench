# Contract cases

Behaviour shared by every core is specified once, here, as JSON in / JSON out. Each core runs the
same cases natively, so no case may depend on how one language models a type.

## Layout

`contract/cases/*.json` — one file per case. The file name, without `.json`, is the test name, so
name it for the behaviour (`paging-stops-when-remote-has-no-more.json`). Feature cases arrive
with the issues that implement the feature.

`contract/shapes.json` — the field names of a `detail` product, listed once: `{"detail": ["id", …]}`.

## A case

```json
{
  "steps": [
    { "step": "ingest", "args": { "requestId": 1, "status": 200, "body": "{\"products\": []}" },
      "expect": { "accepted": 0, "rejected": 0 } },
    { "step": "page", "args": { "size": 20 }, "expect": { "items": [] } },
    { "step": "nextFetch", "expect": null },
    { "step": "stats", "expect": { "rows": 0 } }
  ]
}
```

Every case starts from a fresh core with an empty database, configured with the base URL
`https://dummyjson.com/products` and a page size of 20. Steps run in order against that core.

| Field | Meaning |
|---|---|
| `step` | The contract call: `ingest`, `page`, `detail`, `nextFetch`, `refresh`, `categories` or `stats` (see `SPEC.md`, "Shared core contract") |
| `args` | The call's parameters by name; omit when it takes none. Byte arguments such as `ingest`'s `body` are UTF-8 strings. |
| `expect` | The exact JSON the call must return; `null` for "nothing". A `detail` product lists only the fields the case is about (see Runners). |

A case about opening a core has `open` and `expectOpen` in place of `steps`:

```json
{ "open": { "dbPath": "<unwritable>" }, "expectOpen": { "error": "open-failed" } }
```

The runner picks a path no core can create a database at (one under a regular file), opens a core
there through the opener its caller passes, and compares what the opener returns with `expectOpen`.

The result shapes in the example are illustrative: each step's result is fixed by the issue that
adds its first case.

## Step results

| Step | Result |
|---|---|
| `ingest` | `{"accepted": n, "rejected": m}` — a product that isn't an object, has no integer `id` or `stock`, no string `title`, `description`, `category` or `thumbnail`, a `price`, `discountPercentage` or `rating` that isn't a JSON number, or `tags` that aren't an array of strings, is rejected and counted; a missing `brand` is stored as `null`; unknown fields are ignored. Accepted products are upserted by `id` in one transaction, replacing their tags. `{"error": "invalid-json"}` when the body isn't JSON or nests deeper than the core's decoder takes (see Limits); `{"error": "not-a-product-page"}` when it is JSON but not an object with a `products` array. `{"error": "unknown-request"}` when `requestId` isn't the pending request's id; `{"error": "http-status", "status": n}` when `status` isn't 2xx. Only a stored page completes the pending request; after any error it stays pending. |
| `nextFetch` | `{"requestId": n, "url": s}` — the pending request: `<baseUrl>?limit=<page size>&skip=<skip>`, starting at id 1 and skip 0. Each stored page moves to the next id and `skip` + page size. `null` once that reaches the `total` the API last reported (a page whose `total` is missing or not a number keeps the total reported before, which is unknown until a page reports one). |
| `refresh` | `null`. Starts a new walk: the pending request moves to the next id at skip 0. When the page that brings a walk to its end is stored, every product that walk did not return is soft-deleted; a walk that stops before its end deletes nothing. A soft-deleted product stays stored but drops out of `page` and `detail` until a later page returns it again. |
| `page` | `{"items": [{"id": n, "title": s, "price": x, "discountedPrice": x, "rating": x, "thumbnail": s}, …], "nextCursor": n}` — summaries of up to `args.size` stored products that aren't soft-deleted (`discountedPrice` as in `detail`) in `args.query.sort` order, starting after `args.cursor`, the `id` of the previous page's last item (from the first product when it is `null`). With the `id` sort any cursor works; with the others it must be a stored product's `id`. `args.query` is optional, and so is each of its fields; the products kept are those every given field keeps. `text: s` keeps products whose `title` or `brand` contains `s`, ignoring ASCII case, with `%` and `_` taken literally; an empty `text` keeps every product. `category: s` keeps products whose `category` is exactly `s`. `minPrice: x` and `maxPrice: x` keep products whose `discountedPrice` is at least / at most `x`. `sort` is `"id"` (the default, ascending), `"price-asc"` or `"price-desc"` (by `discountedPrice`) or `"rating-desc"`; ties order by ascending `id`. `nextCursor` is the last item's `id` when more products follow, `null` otherwise. `{"error": "invalid-page-size"}` when `size` ≤ 0; `{"error": "storage-failed"}` when the storage fails to read the page. |
| `detail` | Fields as listed in `shapes.json`: `{"id": n, "title": s, "description": s, "category": s, "brand": s\|null, "price": x, "discountPercentage": x, "discountedPrice": x, "rating": x, "ratingBucket": s, "stock": n, "stockStatus": s, "thumbnail": s, "tags": [s, …]}` for the stored product with `args.id`, tags in the order ingested; `null` when there is none or it is soft-deleted; `{"error": "storage-failed"}` when the storage fails to read it. Three fields are derived: `discountedPrice` is `price × (1 − discountPercentage / 100)` rounded half up to cents, computed so binary floating point cannot shift a half cent (9.99 at 7.17% → 9.27, 0.05 at 50% → 0.03), for the inputs under Limits; `ratingBucket` is `"excellent"` for a rating ≥ 4.5, `"good"` ≥ 4.0, `"fair"` ≥ 3.0, else `"poor"`; `stockStatus` is `"out-of-stock"` for 0, `"low-stock"` for 1–9, `"in-stock"` for 10 and more. |
| `categories` | `[s, …]` — the distinct `category` of the stored products that aren't soft-deleted, sorted ascending by code point; `[]` when there are none; `{"error": "storage-failed"}` when the storage fails to read them. |
| `stats` | `{"productCount": n, "deletedCount": m}` — the number of distinct products stored, soft-deleted ones included, and how many of them are soft-deleted; `{"error": "storage-failed"}` when the storage fails to count them. |

## Limits

The cores may differ outside these limits, so no contract case goes past them.

- **`discountedPrice`** is defined for a `price` from 0 to 922,337,203 and a `discountPercentage` from
  0 to 100. `ingest` doesn't check either range: it stores a product outside them, and its
  `discountedPrice` is undefined, as are the `minPrice`, `maxPrice` and price sort that read it. Above
  that price KMP and Lua overflow a 64-bit integer (923,000,000 at 0% comes out negative), while Rust
  computes in 128 bits. The cores also round a negative result differently.
- **How deeply a body may nest** is each decoder's own limit, counting the outermost object as level 1.
  Rust (serde_json) takes 127 levels and Lua (lua-cjson) 1,000; one more is `invalid-json`. KMP
  (kotlinx.serialization) sets no limit, so its stack is the limit for nested arrays: 100,000 of them
  throw a `StackOverflowError` on the JVM instead of returning a result. A case stays within 127.

## Changing a result or a required field

Runners compare whole results for every step but `detail`, and every product body must pass
`ingest`, so a shape change reaches well past the new case. Count these into the issue's size
before starting:

- **A field added to `detail`:** `shapes.json`, `detail-returns-every-field-of-an-ingested-product`,
  the step's row above and both contract adapters (below). Other cases leave it out unless they
  are about it.
- **A field added to another step's result:** every case with that step (`grep -l '"step": "page"'
  contract/cases/*`), the step's row above, and both contract adapters:
  `core-kmp/src/jvmTest/kotlin/bench/core/KmpContractCore.kt` and the app's
  `android/app/src/test/kotlin/bench/android/core/SharedCoreContract.kt`. The app runs these cases
  through its adapter, so its own type in `android/app/src/main/kotlin/bench/android/core/`
  (`SharedCore.kt`, mapped in `KmpSharedCore.kt`) gains the field too.
- **A new required input field:** every product body in `contract/cases`, the core's tests that
  ingest products (`IngestStorageTest`, `AndroidDriversTest`), the app's adapter tests
  (`KmpSharedCore*Test`, `FakeSharedCoreTest`, `Summaries.kt`) and the benchmark's
  `android/fixtures/src/main/kotlin/bench/fixtures/ProductFixtures.kt`.
- **A new argument to a step** (a `page` query field, say): the core's own type for it in
  `core-kmp/src/commonMain/kotlin/bench/core/` (`Query.kt`), both contract adapters, and the app's
  `SharedCore.kt` with `KmpSharedCore.kt` and the test `FakeSharedCore.kt`, because the app runs
  every case too. Both adapters read an optional argument with `args["name"]` and a default, never
  `getValue`: existing cases omit it, and `getValue` fails them with `Key … is missing` before the
  core runs.
- **A new step:** the `step` row's list of calls and a row in the step table above, and the
  call in `SPEC.md`'s "Shared core contract" block, which the `step` row points to. The KMP
  runner's `ContractCore` interface and its dispatch in `ContractRunner.kt` (with the runner's
  `FakeCore`), both contract adapters, the core's `Core.kt`, and the app's `SharedCore.kt` with
  `KmpSharedCore.kt` and the test `FakeSharedCore.kt`.

The iOS app mirrors the Android one: wherever a bullet names `SharedCore.kt`, `KmpSharedCore.kt` or
`SharedCoreContract.kt`, change its Swift twin in `ios/SharedCoreBench/Core/` or
`ios/SharedCoreBenchTests/Contract/` too.

## Runners

A core's runner turns each case file into its own test, sends every step (or the `open`) to the core and compares
the result with `expect` as JSON values, so key order and whitespace don't matter. Numbers are
compared as written, though: the cores return prices as doubles, so a whole-number price is
written `10.0` in `expect`, never `10`. It fails:

- on the first step whose result differs, naming the file, step index and step type, with the
  expected and actual JSON pretty-printed;
- on a `detail` product whose fields aren't exactly those `shapes.json` lists, naming the missing
  or extra fields, whatever its `expect` lists;
- on a step type it doesn't know, naming the file and step index.

A `detail` product is compared only on the fields its `expect` lists, and the actual JSON shown is
cut to those fields. `null` and `{"error": …}` results are compared whole, like every other step.
The runner reads `shapes.json` from the directory above the cases.

| Core | Runner |
|---|---|
| KMP (JVM) | `core-kmp/contract-runner/src/main/kotlin/bench/contract/ContractRunner.kt`, run over `contract/cases` by `core-kmp/src/jvmTest/kotlin/bench/core/KmpContractTest.kt` |
| Rust | `core-rust/contract-runner/src/lib.rs`, run over `contract/cases` by `core-rust/tests/contract.rs`; cases the core doesn't pass yet are listed in `core-rust/contract-pending` |
| Lua | `core-lua/spec/contract/runner.lua`: `run_case` runs one case file and `run_all` a directory of them, with `open` cases through the opener it is given; `core-lua/spec/contract_spec.lua` runs it over `contract/cases` through its adapter, which answers a step the core doesn't have yet with `{"error": "not-implemented"}`. Cases the core doesn't pass yet are listed in `core-lua/contract-pending`. A core answers JSON `null` with `runner.null`. It compares results as Lua values, where an integer and a float differ, so a core returns a price as a float; an empty table is both `[]` and `{}` |
| iOS (Swift) | `ios/SharedCoreBenchTests/Contract/ContractRunner.swift`; the test target bundles `contract/cases` as its `cases` folder and `shapes.json` beside it (`ios/project.yml`) |

The KMP runner object has 10 functions, and detekt's `TooManyFunctions` fails at 11
([android/README.md → detekt size limits](../android/README.md)). Put a new helper at file level, as
`case` and `unwritablePath` are. Folding or extracting the object's existing functions to make room
reshapes code on `main`, and review fails it (#571).

## Fixture pages

`contract/fixtures/*.json` are golden product pages from Android's `ProductFixtures`
(`android/fixtures/`), the generator both apps' fixture mode serves, so the iOS port
(`ios/SharedCoreBench/ProductFixtures.swift`) must reproduce them byte for byte.
`seed-<S>-records-<N>-skip-<K>.json` is the 20-product page at `skip` K of N records for seed S. They were
made with the Kotlin compiler Android Studio bundles; regenerate them the same way if the generator changes:

```bash
kotlinc="/Applications/Android Studio.app/Contents/plugins/Kotlin/kotlinc/bin/kotlinc"
bash "$kotlinc" android/fixtures/src/main/kotlin/bench/fixtures/ProductFixtures.kt -d /tmp/fixtures
for skip in 0 20; do
  bash "$kotlinc" -cp /tmp/fixtures \
    -e "print(bench.fixtures.ProductFixtures.page(20, 7L, $skip, 100).decodeToString())" \
    > contract/fixtures/seed-7-records-100-skip-$skip.json
done
```

The script is run with `bash` because the bundled `kotlinc` isn't marked executable.
