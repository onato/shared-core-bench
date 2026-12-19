# Recorded bench run, 2026-12-19

The run the report and the verdicts use (#327): both platforms × KMP, Rust and Lua × embedded, batched
and chatty storage, plus the app suites (cold start and scrolling) on each core, embedded. Every
earlier table in a checkpoint was a smoke run.

## What it ran on

| | |
|---|---|
| Git SHA | `b0e10a3` |
| Host | `MacBookPro18,2`, macOS 26.7.3, on mains power |
| Android | **Emulator**, not a device: AVD `scb-327`, `sdk_gphone64_arm64` (Pixel 9 profile), API 36, release build |
| iOS | **Simulator**, not a device: iPhone 17 Pro, iOS 26.5, Release build |

The owner chose an emulator and a simulator over waiting for phones. So the numbers compare the
cores within a platform and support nothing absolute; never compare Android with iOS. The simulator
reports no scroll hitches.

The host wasn't empty: the owner's own apps stayed open (browsers, a torrent client, a media player),
and `fseventsd` used most of a core throughout. The Ralph loop and every other simulator and emulator
were stopped.

## Files

- `results.csv`: every timing and peak-memory row, both platforms. `host_load` on each row is the
  load the benchmark saw.
- `build_times.csv`: `make bench-build`, clean and incremental builds per core and platform.
- `static.csv`: `make bench-static`, binary sizes and lines of glue (needs no device).

## KMP's paging and search rows: rerun (#856)

KMP's embedded `page10000RowsBy20`, `page10000RowsBy20WithSearch` and `search10000Rows` rows, on both
platforms, come from a rerun on 2026-12-19 at `ba6e555`, after #855 gave KMP one query per sort order. Its earlier
query sorted every row for each page, so the original rows measured that query. Everything else is from
`b0e10a3`. Same emulator (`scb-327`, API 36) and same simulator (QA Pool 1, iOS 26.5).

| Run | Before (1, 5, 15 min) | After | Kept |
|---|---|---|---|
| Android, `make bench PLATFORM=android CORE=kmp STORAGE=embedded SUITE=core` | 3.62 7.14 7.78 | 12.86 8.99 8.25 | no: paging 1.87, paging with search 1.74 |
| Android, second run | 3.71 5.75 6.80 | 10.31 7.38 6.97 | no: search 3.14 |
| Android, third run | 3.37 5.75 6.38 | 10.87 7.27 6.70 | **yes**: all within 1.35 |
| iOS, `make bench PLATFORM=ios CORE=kmp STORAGE=embedded SUITE=core` | 3.99 6.55 7.38 | 5.01 6.47 7.30 | **yes**: all within 1.15 |

The three Android runs agree on the medians (paging 521–556 ms, paging with search 285–302, search
0.31–0.45 ms); only the spread moved.

## Load averages

Each command waited for a 1-minute load average under 4 before it started (`sysctl -n vm.loadavg`).
The emulator and Gradle push it to 9–13 while a run is under way.

| Step | Before (1, 5, 15 min) | After |
|---|---|---|
| Android, `make bench` | 3.74 7.00 7.48 | 10.55 6.82 5.88 |
| Android, `SUITE=app` (second attempt) | 3.91 8.94 9.15 | 12.54 13.34 13.19 |
| iOS, `make bench` | 3.47 8.79 11.31 | 7.64 8.75 10.20 |
| iOS, `SUITE=app` | 3.63 6.50 8.98 | 3.09 3.42 4.12 |
| `make bench-build` | 3.24 3.45 4.12 | 6.98 19.30 16.21 |
| Android KMP embedded, rerun | 3.94 14.82 14.81 | 13.09 7.43 7.37 |
| Android KMP batched, rerun | 3.46 5.77 6.72 | 9.45 5.61 5.32 |
| Android KMP chatty, rerun | 3.19 4.73 5.06 | 10.09 6.01 5.22 |
| Android Rust embedded, rerun | 3.89 5.21 5.04 | 9.29 6.43 5.61 |
| Android Rust chatty, rerun | 3.60 5.40 5.39 | 9.13 6.16 5.51 |
| Android Lua embedded, rerun | 3.57 5.15 5.21 | 12.90 7.78 6.21 |
| Android Lua chatty, rerun | 3.71 5.93 5.71 | 13.00 6.74 5.75 |

## Reruns

- **Android app suite: two attempts.** The first failed at KMP's `coldStartFromCache1000Products` with
  "Target package bench.android is not running", with no crash in the emulator's crash log and the
  load at 13. The second passed every test; its rows are the ones here.
- **Android storage variants: two runs each where the first was unsteady.** After the first run, 7 of
  the 9 Android core × storage variants had a storage row with p95 over 1.5× its median. Each was run
  again, and the steadier run of the two is kept whole (every non-boundary row of that variant):

  | Variant | Kept | Storage rows still over 1.5× |
  |---|---|---|
  | KMP embedded | rerun | none |
  | KMP batched | rerun | `ingest100Products` 1.73 |
  | KMP chatty | rerun | `ingest100Products` 1.74 |
  | Rust embedded | rerun | none |
  | Rust batched | first | none |
  | Rust chatty | first | `ingest100Products` 1.60 |
  | Lua embedded | first | `ingest100Products` 1.54 |
  | Lua batched | first | none |
  | Lua chatty | first | `ingest100Products` 1.80 |

  Only `ingest100Products`, the shortest storage workload, stayed over the limit, in both runs. The
  owner accepted these rows as they are (ruling on #327, 2026-12-19): Android `ingest100Products` is
  labelled noisy, and a difference in it between cores or variants counts as a tie. This is an
  exception for that row in this run; the steadiness rule itself stands.
- **iOS:** every storage row was steady on the first run.

## Other unsteady rows

26 non-storage rows have p95 over 1.5× the median (compare `p95_ns` with `median_ns`). Most are
short timings on the emulator or the app suite's frame and start-up measures, within 2.6×. Seven are
wider, and a verdict shouldn't rest on them alone: Android Rust `records20` (50×), iOS KMP
`stringRoundTrip1024Bytes` (19×), iOS Lua `bytesIn1024Bytes` (13×), Android KMP `decode100Products`
(3.8×), iOS KMP `stringRoundTrip102400Bytes` (3.3×), Android Lua `stringRoundTrip16Bytes` (3.2×) and
Android Lua `stringRoundTrip1024Bytes` (2.8×).

## Two rows that didn't reproduce

Android Rust batched has `ingest100Products` at 5.6 ms and `ingest1000Products` at 25.2, steady but faster
than embedded and little more than the decode alone. `IngestBenchmark` was repeated for that variant while
the verdict was written (#787), on a new emulator of the same kind at `cd82344`, from a load of 3.99:

| Row | Recorded | Repeat |
|---|---|---|
| `ingest100Products` | 5.6 ms | 40.4 ms |
| `ingest1000Products` | 25.2 ms | 187.4 ms |
| `ingest10000Products` | 1 462 ms | 1 521 ms |

The cause isn't known. `results.csv` keeps the recorded rows, and no verdict uses the first two.
