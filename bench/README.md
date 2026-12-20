# Comparing bstr implementations

[Measured results and raw data](results/2026-12-18/README.md) cover one
x86-64 machine running Jacket 0.40.0. To reproduce those measurements or
verify their source hashes, use [Jaiverse v0.40.0](https://github.com/sstadick/jaiverse/tree/v0.40.0)
with that toolchain. For NEON throughput, run the benchmarks on native ARM64.
`jacket bench -E 'module(bstr)'` runs the shorter, Jai-only development suite.

## Compare against Jacket

Run `python3 bench/compare_jacket.py` with Jacket and Python 3.11+ on the
machine you want to measure. No sibling checkouts are needed. The script
compares forward and reverse misses over 512 KiB of binary data for sets
of one, two, three, four and six bytes. It checks every result and prints
median microseconds per scan. A Jai/Jacket ratio below 1 favors bstr.

The script builds two executables from the same search driver. In a combined
`jacket bench` build on x86-64 with Jacket 0.40.0, stock byte search called
`splat` four times per 128 bytes. Its standalone executable broadcast the
byte once before the loop. The separate builds here match the full comparison.

## Reproduce

From the Jaiverse root, point these variables at existing checkouts. The two
library paths refer to package directories. The other two paths refer to the
roots of the upstream checkouts. Use a CPU in your process's affinity mask.
On Linux, `taskset -pc $$` shows the available list.

```sh
goose_pkg=../goose-projects/gooseverse/packages/goose-bstr
mojo_pkg=../mojo-projects/mojoverse/packages/mojo-bstr
memchr=/path/to/memchr
rebar=/path/to/rebar
cpu=4
results=target/results

python3 tests/api.py --goose "$goose_pkg" --mojo "$mojo_pkg"
python3 tests/differential.py
python3 bench/build.py --goose "$goose_pkg" --mojo "$mojo_pkg" \
    --memchr "$memchr" --rebar "$rebar"
python3 bench/verify.py

python3 bench/rebar/run.py --memchr "$memchr" --cpu "$cpu" \
    --output "$results/rebar" --rounds 3
python3 bench/direct.py --goose "$goose_pkg" --cpu "$cpu" \
    --suites substring byteset operations --samples 5 --sample-ms 10 \
    --output "$results/direct.csv"
python3 bench/direct.py --goose "$goose_pkg" --cpu "$cpu" \
    --suites boundary --samples 5 --sample-ms 4 --output "$results/boundary.csv"
python3 bench/report.py "$results" --check-sources
```

The report also accepts a separate short-record run. For this measurement
use `in.gz` from the [pinned find-memchr tree](https://github.com/gsauthof/find-memchr/tree/6b0e99b54c9b60b9aaf615d33437a8139162524f).
The report checks the uncompressed input hash against goose-bstr's corpus.

```sh
gzip -dc /path/to/find-memchr/in.gz > target/aspell-records
python3 bench/direct.py --goose "$goose_pkg" --cpu "$cpu" \
    --suites records --records target/aspell-records --samples 9 --sample-ms 50 \
    --output "$results/records.csv"
python3 bench/report.py "$results" --check-sources
```

Use fresh output paths for a new measurement. To verify counts without
recording timings, use `--rounds 0` for Rebar or `--samples 0` for the
direct inputs. This is useful when checking an emulated [ARM64 build](../tests/README.md#arm64-and-neon).
To recalculate the included report from the raw data alone, run
`python3 bench/report.py bench/results/2026-12-18`. Only Python 3.11+ is needed
for that step.

The comparison harness targets Linux. It needs Git, Cargo, Clang, Jacket,
Goose with its goose-simd v0.2.0 dependency, and a working Pixi environment
for mojo-bstr. The build uses `pixi run --as-is`. It exports the pinned
memchr tree to temporary storage and keeps build artifacts under
`target/compare`. The saved [environment](results/2026-12-18/rebar/environment.json)
records revisions, flags, tool versions, CPU, source hashes and binary hashes.

| Input | Revision used |
| --- | --- |
| goose-bstr | `1e4a78e2f3d82252f7202a285b2548efa0ae8ce5` |
| Mojoverse | `099b3927dfe32bb4d652ad0520476269f980c20c` |
| memchr | `5fdb40c054e1fff359a2f7bdf7f87a13b34b465d` |
| rebar | `463d00f31887e84c38467805b9e3122c314b9521` |

## What is timed

- **Jai** uses the project's pinned Jacket version with `-o`. **Jacket**
  builds the same runners with `STOCK` defined. [The adapter](stock.jai)
  calls `Extensions/Text` on Jacket 0.47.0. The archived results used
  `Extensions/Byte_Search` on 0.40.0. Parsing and input setup take place
  outside the timer.
- **Goose** uses `goose --standalone -O2` followed by `clang -O3`. **Mojo**
  uses `mojo build -O3`. Both run their own search and Rebar implementations.
- **Rust bstr** runs bstr 1.13.1. The [Rebar adapter](rebar/bstr.rs) calls
  `ByteSlice` and `Finder`, and shares the upstream KLV input reader and timer.
  For the direct search suite it uses goose-bstr's Rust oracle runner.
- **Rust memchr** is a separate upstream Rebar engine. Its runner package
  still identifies itself as 2.8.2 in the CSV. It links the 2.8.3 source
  from the pinned checkout.

### Rebar

The [driver](rebar/run.py) adds matching engine names to the upstream memchr
definitions and checks that removing those names restores every definition.
It verifies the expected counts before recording 189 operations from 96 fixtures
per engine per round. This includes forward and reverse one-, two- and three-byte
search, one-shot and prepared substring counts, and two multiple-pattern models.
Each round rotates engine order. Limits per measurement are 50 ms of warmup,
100 ms of measurement and 20,000 iterations. Fast cases can reach the iteration
cap first. A reported Rebar time is for the complete operation, which can
include many successive searches.

### Direct comparisons

[The driver](direct.py) reuses goose-bstr's deterministic generators for
186 substring workloads, 52 byte-set workloads and 804 lengths and placements
around algorithm boundaries. It adds 29 workloads for ASCII, multilingual,
malformed and truncated input. The [additional runners](operations) measure
UTF-8 validation, the first non-ASCII byte, iterators, case conversion,
replacement, escaping and lossy conversion. Owned transformations include
allocation and release, including `into_owned()` for Rust's lossy conversion.

Each process reads the input before timing and discards a full warmup pass.
The drivers use language-specific optimizer barriers and rotate engine order
between samples. Each timed batch is calibrated independently to a target
duration. The driver checks the checksum on every invocation, including
calibration. For owned transformations the checksum uses the output length.
The differential tests separately check the actual contents. Tiny searches
can be dominated by barriers, timing resolution and dispatch.

The report gives each paired workload equal weight. It keeps the 804 boundary
workloads separate so those short inputs do not dominate the main result.
The records run times a pass over 14,972 dictionary entries, finding each
newline and the first pipe within that line. It checks the sum of the prefix
lengths including the pipe. File reads and output are outside the timer.
The CSV files retain per-round or per-batch measurements, and the JSON files
record their checksums. `--check-sources` also compares local implementation
and runner sources with the recorded build.
