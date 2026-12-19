# Verdict

From the recorded run of 2026-12-19 (`report/recorded/2026-12-19`, git SHA `b0e10a3`), on an Android emulator and an iOS simulator. The numbers compare the cores within one platform. They are not what a phone would show, and Android is never compared with iOS. Figures are medians. A difference smaller than the wider p95 − median of the two rows is called a tie, and so is any difference in Android's `ingest100Products`, which the run labels noisy.

## UniFFI is slow: held in part

- **Android, held for calls and callbacks.** A call costs 0.44 µs, against 0.18 for Lua's JNI and about 0.001 for KMP (`noOp100000Calls`). A callback costs 10 µs, against 0.27 and 0.006 (`callback10000Calls`). The bindings go through JNA.
- **iOS, refuted for calls.** A call costs 2.5 ns, the least of the three: Lua 17, KMP 116. Its callback is the dearest, but at 94 ns (KMP 70, Lua 14).
- **Copying costs on both.** 1 MB in takes 2.3 ms on Android and 2.5 on iOS, against Lua's 0.26 and 0.10 (`bytesIn1048576Bytes`). On iOS 2 000 records take 3.7 ms, against 1.4 for Lua and 0.73 for KMP (`records2000`).
- **A coarse API hides it.** Rust has the fastest decode on both platforms, and no start-up or scrolling row separates it from the others.

## Lua is slowest: refuted, except for two kinds of work

- **Held for decoding on iOS.** 10 000 products take 73 ms, against 57 for KMP and 24 for Rust (`decode10000Products`). On Android, Lua and KMP tie, and Rust takes half as long as Lua. The pure-Lua decoder is 2.1 times slower again on iOS and 2.8 on Android (`decode10000ProductsDkjson`).
- **Held for records on Android.** 2 000 take 16.6 ms, against 4.4 for Rust and 0.74 for KMP (`records2000`).
- **Refuted for storage work.** Ingesting 10 000 products ties with Rust on Android (797 ms and 861) and is 12 % behind it on iOS (109 and 97). Paging and search tie with Rust on Android and are ahead of it on iOS. SQLite and lua-cjson, both C, do most of that work. Part of the lead is the code and not the language: the Lua core keeps its statements prepared, and the Rust core prepares each one again.

## KMP is free: held for the crossing on Android, refuted on iOS

- **Android, held.** Every boundary row but records takes nanoseconds per call, and KMP has the lowest median on all of them.
- **iOS, refuted for calls.** A call costs 116 ns, the most of the three. Bytes cross without a copy, and its records are the cheapest (`records2000`).
- **The work isn't free on either.** Decoding takes 2.4 times as long as Rust on iOS and 2.8 on Android. Ingesting 10 000 products takes 160 ms against 97 on iOS, and 1 694 against 861 on Android. KMP runs on the OS's SQLite, so the ingest gap isn't only the language.

## Paging and search: KMP pages fastest; search is close

KMP's rows here come from a rerun on 2026-12-19 at `ba6e555` (#856), after #855 gave it one query per sort order. Before that, its single query sorted every row for each page, and these rows compared two queries rather than two technologies.

- **Paging: KMP is fastest on both platforms.** On Android, paging through 10 000 rows takes 521 ms, against 1 062 for Lua and 1 237 for Rust; on iOS, 122 against 156 and 172 (`page10000RowsBy20`). Paging while searching keeps the order: 285, 577 and 643 ms on Android, 63, 81 and 88 on iOS.
- **Search: no clear winner.** On Android KMP takes 0.40 ms, Lua 0.47 and Rust 0.59; on iOS Lua leads at 0.056 ms, with KMP and Rust tied at 0.082 and 0.081 (`search10000Rows`).
- **Not only the boundary.** KMP runs on the OS's SQLite and the other two on a bundled one, so part of any gap here is the database. Every page crosses the boundary once, so the per-call costs above barely show at this size.

## Delegated storage: held for chatty calls, refuted for batched

- **Batched is not close to embedded.** On iOS, ingesting 10 000 products costs 54 % more for KMP, 80 % for Rust and 73 % for Lua. On Android it costs 70 % more for Rust and 126 % for Lua. KMP ties there, on two different SQLites.
- **Chatty is worst for UniFFI on Android, as expected.** It adds 957 ms to the batched 10 000, about 96 µs a product. On iOS it adds 1 µs a product.
- **Chatty is free for KMP, as expected,** and on iOS too. It was expected to hurt Lua, and doesn't: a tie on Android at every size, and at most 6 % on iOS.
- **The read rows say nothing about the boundary for Rust and Lua.** The storage ports run KMP's query, so their overhead, 4 to 40 times the embedded time, is that query again. KMP runs one query both ways, and its delegated reads cost no more than its embedded ones.
- **Two rows are left out.** Android Rust's batched `ingest100Products` and `ingest1000Products` were recorded at 5.6 and 25 ms, faster than embedded. A repeat on 2026-12-19 gave 40 and 187 ms. The cause isn't known. The 10 000 row held (1 462 and 1 521 ms).

## The four questions

- **Boundary.** It matters per call only for UniFFI on Android, and per byte and per record for UniFFI on both. Every other call or callback costs under 0.3 µs. Records are also dear for Lua on Android.
- **Work.** Rust decodes fastest by a factor of two or more. Rust and Lua are close in storage work.
- **End to end.** Nothing shows. On iOS the first page from cache takes 932 to 945 ms on all three cores, a gap no wider than KMP's own spread, and on Android every start-up and scrolling row is a tie. The emulator's start-up and frame times are far from a phone's, so a phone could still show a difference that these rows hide.
- **Everything else.** Hand-written glue, build files left out: 165 lines for KMP, 687 for Rust and 1 612 for Lua on Android; 231, 705 and 757 on iOS. The iOS framework is 2.6 MB for KMP, 3.7 for Rust and 1.4 for Lua. On Android KMP adds 0.1 MB of bytecode, without its dependencies, Rust 2.6 MB of arm64 library and Lua 1.5. Ingesting 10 000 products peaks at 110 MB on iOS for KMP, against 63 for Rust and 61 for Lua, and at 261 MB on Android, against 172 and 163. A clean build takes 87 to 99 s for Rust, 24 to 29 for Lua and 4 to 29 for KMP. Debuggability was not measured.

## Recommendation

- **A Kotlin team, or one starting from an Android app: KMP.** It has the least glue, and nothing at the scale of a screen was slower. Watch peak memory and the SQL.
- **A team that decodes or computes a lot, or that knows Rust: Rust with UniFFI.** Keep the API coarse and storage inside the core, above all on Android.
- **Lua only when the logic must change without an app release.** Its speed is no obstacle. The bridge is: it is the most code by hand, and on Android nothing checks its C against the Kotlin classes it names.

What would change this: a run on phones where a start-up or scrolling row separates the cores; UniFFI's Kotlin bindings without JNA.
