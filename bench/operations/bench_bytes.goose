// Built in a temporary export of goose-bstr with bench/search.build.
import bstr from "..";
import simd_bytes from "github.com/sstadick/goose-simd@v0.2.0";
import os;

extern fn opaque_len(s: const u8[:]) -> i64 = "goostr_bench_opaque_len";
fn opaque(s: const u8[:]) -> const u8[:] { s[..opaque_len(s)] }

inline fn operation(s: const u8[:], n: const u8[:], mode: i64) -> i64 {
    var total = 0;
    if mode == 0 { return bstr::find_non_ascii_byte(s); }
    if mode == 1 { return if bstr::is_utf8(s) { 1 } else { 0 }; }
    if mode == 2 { bstr::chars(s) { total += it; } }
    else if mode == 3 { bstr::fields(s) { total += it.len + 3; } }
    else if mode == 4 { bstr::lines(s) { total += it.len + 3; } }
    else if mode == 5 { bstr::split_str(s, n) { total += it.len + 3; } }
    else if mode == 6 { return opaque_len(bstr::to_ascii_lowercase(s)); }
    else if mode == 7 { return opaque_len(bstr::replace(s, n, " = ")); }
    else if mode == 8 { return opaque_len(bstr::to_str_lossy(s)); }
    else {
        assert(mode == 9);
        return opaque_len(bstr::escape_bytes(s));
    }
    return total;
}

fn main() {
    let argv = args();
    assert(argv.len == 5);
    var h: u8[>..] = [];
    var n: u8[>..] = [];
    assert(read_file(argv[1], h));
    assert(read_file(argv[2], n));
    let iterations, ok = parse_int(argv[4]);
    assert(ok && iterations > 0);
    let modes = ["non-ascii", "valid", "chars", "fields", "lines", "split", "lower", "replace", "lossy", "escape"];
    var mode = -1;
    for name, i in modes { if argv[3] == name { mode = i; } }
    assert(mode >= 0);
    var checksum = 0;
    var elapsed = 0;
    for pass in 2 {
        checksum = 0;
        let start = clock_ns();
        for i in iterations {
            checksum += operation(opaque(h), opaque(n), mode) + 1;
        }
        elapsed = clock_ns() - start;
    }
    print(elapsed, " ", checksum);
}
