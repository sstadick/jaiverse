// Search and transform arbitrary bytes, including embedded NULs and malformed UTF-8.
//
// Inputs are Jai strings. Searches return byte offsets or -1. Finders, iterators and slices
// borrow their input. Keep it alive and unchanged. Free owned results with `free`. Pass only
// writable storage to procedures that modify bytes in place.
//
// ```jai
// assert(find("a\0b", "\0") == 1);
// assert(rfind("ababa", "aba") == 2);
// ```

#load "search.jai";
#load "sets.jai";
#load "iterators.jai";
#load "utf8.jai";
#load "bytes.jai";
#load "fields.jai";

#scope_module
#import "Basic";
#import "Extensions/SIMD";
Search :: #import "Extensions/Byte_Search";

has_avx2 :: inline () -> bool {
    #if CPU == .X64 return !#compile_time && cpu_features().avx2;
    else return false;
}

// NEON can test a whole block with a reduction. Packing one bit per lane
// costs several more instructions, so defer it until a match needs locating.
has_matches :: inline (mask: Mask(u8, $N)) -> bool {
    #if CPU == .ARM64 return any(mask);
    else return to_bits(mask) != 0;
}

pair_bits :: inline (lo: Mask(u8, 16), hi: Mask(u8, 16), offset: int) -> u64 {
    #if CPU == .ARM64 {
        if none(lo | hi) return 0;
    }
    return to_bits(lo) | (to_bits(hi) << offset);
}

view :: inline (s: string, lo: int, hi: int) -> string {
    assert(0 <= lo && lo <= hi && hi <= s.count);
    return .{ hi - lo, s.data + lo };
}

// The last load overlaps previously checked bytes. Keep this calculation inline
// so crossing a target-feature boundary doesn't spill the vectors on every block.
block_start :: inline (count: int, done: int, $width: int, $back: bool) -> int {
    if back return ifx count - done < width then 0 else count - done - width;
    return ifx count - done < width then count - width else done;
}

// With Jacket 0.40, SIMD.splat can remain a call inside the scan. The
// fixed-size byte fill compiles to an inline broadcast in both runners.
broadcast :: inline ($V: Type, byte: u8) -> V {
    #assert V.T == u8;
    result: V = ---;
    memset(*result, byte, V.N);
    return result;
}
