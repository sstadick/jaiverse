// Minimal WASI command runner for Jacket's Wasm64 test executables.
const { readFileSync } = require("node:fs");
const { WASI } = require("node:wasi");

const wasi = new WASI({
    version: "preview1",
    args: process.argv.slice(2),
    returnOnExit: true,
});
const program = new WebAssembly.Module(readFileSync(process.argv[2]));
const instance = new WebAssembly.Instance(program, wasi.getImportObject());
process.exitCode = wasi.start(instance);
