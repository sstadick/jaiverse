# Testing Jaiverse

Run these commands from the repository root with Jacket 0.40.0.

```sh
jacket test
jacket test -E 'module(bstr)'
jacket test -E 'module(io)'
jacket test --no-doc -- -o
```

The first command includes executable documentation examples. The next
two select one module each. The last builds optimized tests without docs.
The protected-memory test runs on Linux and macOS.

## Byte string checks

With Cargo installed, run `python3 tests/differential.py` to compare
byte-for-byte snapshots against Rust `bstr` 1.13.1 using the
[locked oracle](oracle).

To check public names against the sibling packages and check Jacket
documentation coverage, supply both source directories.

```sh
python3 tests/api.py --goose /path/to/goose-bstr --mojo /path/to/mojo-bstr
```

With `wasm-ld` on the path and Node 24, run the portable `bstr` tests with
the [WASI runner](wasi.cjs).

```sh
jacket test -E 'module(bstr)' --no-doc --os wasm --runner "node $PWD/tests/wasi.cjs" -- -o
```

## ARM64 and NEON

ARM64 builds use NEON automatically. On an ARM64 machine use `jacket test`
and `jacket bench -E 'module(bstr)'`. On Linux with an AArch64 cross compiler,
its sysroot and QEMU user mode, you can check the optimized ARM64 code from
another architecture.

```sh
target=aarch64-unknown-linux-gnu
runner="qemu-aarch64 -cpu cortex-a72 -L /usr/aarch64-linux-gnu"
jacket test -E 'module(bstr)' --no-doc --target "$target" --runner "$runner" -- -o
python3 tests/differential.py --target "$target" --runner "$runner"
```

Adjust `-L` to the target sysroot. Set `JAIC_LINKER` if Jacket needs help
finding the cross linker. The differential test runs Rust on the host and
Jai under the runner. For a native ARM64 comparison with stock Jacket,
run `python3 bench/compare_jacket.py` on that machine.

See the [benchmark guide](../bench/README.md) for the full comparisons.
