// First occurrence of a byte, or -1. NUL is an ordinary byte.
//
// ```jai
// assert(find_byte("a\0b", 0) == 1);
// assert(rfind_byte("a\0b\0", 0) == 3);
// ```
find_byte :: inline (s: string, byte: u8) -> int {
    return small_set(s, byte, 0, 0, 0, 1, false, false);
}

// Last occurrence of a byte, or -1.
rfind_byte :: inline (s: string, byte: u8) -> int {
    return small_set(s, byte, 0, 0, 0, 1, true, false);
}

// Like [find_byte] with the needle first.
memchr :: inline (a: u8, s: string) -> int {
    return find_byte(s, a);
}

// Like [rfind_byte] with the needle first.
memrchr :: inline (a: u8, s: string) -> int {
    return rfind_byte(s, a);
}

// First occurrence of either byte, or -1.
memchr2 :: inline (a: u8, b: u8, s: string) -> int {
    return small_set(s, a, b, 0, 0, 2, false, false);
}

// Last occurrence of either byte, or -1.
memrchr2 :: inline (a: u8, b: u8, s: string) -> int {
    return small_set(s, a, b, 0, 0, 2, true, false);
}

// First occurrence of any of the three bytes, or -1.
memchr3 :: inline (a: u8, b: u8, c: u8, s: string) -> int {
    return small_set(s, a, b, c, 0, 3, false, false);
}

// Last occurrence of any of the three bytes, or -1.
memrchr3 :: inline (a: u8, b: u8, c: u8, s: string) -> int {
    return small_set(s, a, b, c, 0, 3, true, false);
}

// First byte in the set, or -1. Order and duplicates in the set have no effect.
//
// ```jai
// assert(find_byteset("name=value;", "=;") == 4);
// assert(rfind_byteset("name=value;", "=;") == 10);
// assert(find_not_byteset("  \tname", " \t") == 3);
// ```
find_byteset :: inline (s: string, set: string) -> int {
    return scan_set(s, set, false, false);
}

// Last byte in the set, or -1.
rfind_byteset :: inline (s: string, set: string) -> int {
    return scan_set(s, set, true, false);
}

// First byte outside the set, or -1.
find_not_byteset :: inline (s: string, set: string) -> int {
    return scan_set(s, set, false, true);
}

// Last byte outside the set, or -1.
rfind_not_byteset :: inline (s: string, set: string) -> int {
    return scan_set(s, set, true, true);
}

#scope_module

scan_set :: inline (s: string, set: string, $back: bool, $invert: bool) -> int {
    if s.count == 0 return -1;
    if !invert && set.count > 0 {
        edge := ifx back then s.count - 1 else 0;
        if s[edge] == set[0] return edge;
    }
    if set.count == {
        case 0;
            if !invert return -1;
            return ifx back then s.count - 1 else 0;
        case 1; return small_set(s, set[0], 0, 0, 0, 1, back, invert);
        case 2; return small_set(s, set[0], set[1], 0, 0, 2, back, invert);
        case 3; return small_set(s, set[0], set[1], set[2], 0, 3, back, invert);
        case 4; return small_set(s, set[0], set[1], set[2], set[3], 4, back, invert);
    }
    #if CPU == .ARM64 {
        if s.count >= 16 return neon_large_set(s, set, back, invert);
    }
    return large_set(s, set, back, invert);
}

large_set :: (s: string, set: string, $back: bool, $invert: bool) -> int {
    members: [256] u8;
    for byte: set members[byte] = 1;
    if set.count >= 256 {
        total := 0;
        for member: members total += member;
        if total == 256 {
            if invert return -1;
            return ifx back then s.count - 1 else 0;
        }
    }
    for k: 0..s.count - 1 {
        i := ifx back then s.count - 1 - k else k;
        if (members[s[i]] != 0) != invert return i;
    }
    return -1;
}

// Store all 256 membership bits in two NEON registers. TBL returns zero
// for indices >= 16, so flipping bit 4 selects the other half of the table.
neon_large_set :: (s: string, set: string, $back: bool, $invert: bool) -> int {
    table: [32] u8;
    for byte: set table[byte >> 3] |= (cast(u8) 1) << (byte & 7);
    lo := load(u8x16, table.data);
    hi := load(u8x16, table.data + 16);
    if set.count >= 256 && reduce_min(lo & hi) == 255 {
        if invert return -1;
        return ifx back then s.count - 1 else 0;
    }
    done := 0;
    while s.count - done >= 64 {
        base := ifx back then s.count - done - 64 else done;
        p := s.data + base;
        m0 := neon_table_mask(p, lo, hi, invert);
        m1 := neon_table_mask(p + 16, lo, hi, invert);
        m2 := neon_table_mask(p + 32, lo, hi, invert);
        m3 := neon_table_mask(p + 48, lo, hi, invert);
        if any(m0 | m1 | m2 | m3) return base + group_offset(m0, m1, m2, m3, back);
        done += 64;
    }
    while done < s.count {
        start := block_start(s.count, done, 16, back);
        matches := neon_table_mask(s.data + start, lo, hi, invert);
        if any(matches) {
            mask := to_bits(matches);
            return start + (ifx back then 63 - leading_zeros(mask) else trailing_zeros(mask));
        }
        done += 16;
    }
    return -1;
}

neon_table_mask :: inline (p: *u8, lo: u8x16, hi: u8x16, $invert: bool) -> Mask(u8, 16) {
    weights := u8x16.{ .[1, 2, 4, 8, 16, 32, 64, 128, 1, 2, 4, 8, 16, 32, 64, 128] };
    bytes := load(u8x16, p);
    rows := bytes >> 3;
    members := lookup(lo, rows) | lookup(hi, rows ^ broadcast(u8x16, 16));
    bits := lookup(weights, bytes & broadcast(u8x16, 15));
    #if invert return eq(members & bits, broadcast(u8x16, 0));
    else return ne(members & bits, broadcast(u8x16, 0));
}

// The group has at least one match. Each pair fits in a u64 even on AVX2.
group_offset :: inline (m0: Mask(u8, $W), m1: Mask(u8, W), m2: Mask(u8, W), m3: Mask(u8, W), $back: bool) -> int {
    lo := to_bits(m0) | (to_bits(m1) << W);
    hi := to_bits(m2) | (to_bits(m3) << W);
    #if back {
        if hi != 0 return 2 * W + 63 - leading_zeros(hi);
        return 63 - leading_zeros(lo);
    } else {
        if lo != 0 return trailing_zeros(lo);
        return 2 * W + trailing_zeros(hi);
    }
}

set_mask :: inline ($V: Type, p: *u8, a: u8, b: u8, c: u8, d: u8, $k: int, $invert: bool) -> Mask(u8, V.N) {
    v := load(V, p);
    mask := eq(v, broadcast(V, a));
    #if k >= 2 mask = mask | eq(v, broadcast(V, b));
    #if k >= 3 mask = mask | eq(v, broadcast(V, c));
    #if k >= 4 mask = mask | eq(v, broadcast(V, d));
    #if invert return ~mask;
    else return mask;
}

// Two adjacent vectors, or overlapping ends for 16 to 31 bytes.
set_pair :: inline (p: *u8, offset: int, a: u8, b: u8, c: u8, d: u8, $k: int, $invert: bool) -> u64 {
    lo := set_mask(u8x16, p, a, b, c, d, k, invert);
    hi := set_mask(u8x16, p + offset, a, b, c, d, k, invert);
    return pair_bits(lo, hi, offset);
}

small_set :: inline (s: string, a: u8, b: u8, c: u8, d: u8, $k: int, $back: bool, $invert: bool) -> int {
    #if invert && k < 4 {
        if s.count == 0 return -1;
        edge := ifx back then s.count - 1 else 0;
        v := s[edge];
        if v != a && (k < 2 || v != b) && (k < 3 || v != c) return edge;
    }
    if s.count < 16 {
        for i: 0..s.count - 1 {
            at := ifx back then s.count - 1 - i else i;
            byte := s[at];
            member := byte == a || (k >= 2 && byte == b) || (k >= 3 && byte == c) || (k >= 4 && byte == d);
            if member != invert return at;
        }
        return -1;
    }
    // Probe before dispatch for short records in a much larger buffer.
    if s.count < 32 {
        offset := s.count - 16;
        bits := set_pair(s.data, offset, a, b, c, d, k, invert);
        if bits == 0 return -1;
        return ifx back then 63 - leading_zeros(bits) else trailing_zeros(bits);
    }
    start := ifx back then s.count - 32 else 0;
    bits := set_pair(s.data + start, 16, a, b, c, d, k, invert);
    // With a nonzero 64-bit mask, 63 XOR the leading zero count is the
    // last matching lane. LLVM can use a single x64 reverse bit scan.
    if bits != 0 return start + (ifx back then 63 ^ leading_zeros(bits) else trailing_zeros(bits));
    // Dispatch once four full AVX2 loads remain after the first 32 bytes.
    #if CPU == .X64 {
        if s.count >= 160 && has_avx2() return set_wide(s, a, b, c, d, k, back, invert);
    }
    return set_blocks(u8x16, s, a, b, c, d, k, back, invert);
}

set_wide :: no_inline (s: string, a: u8, b: u8, c: u8, d: u8, $k: int, $back: bool, $invert: bool) -> int #target_features "avx2" {
    return set_blocks(u8x32, s, a, b, c, d, k, back, invert);
}

set_blocks :: inline ($V: Type, s: string, a: u8, b: u8, c: u8, d: u8, $k: int, $back: bool, $invert: bool) -> int {
    W :: V.N;
    done := 32;
    // Keep scanning short records two vectors at a time. The final pair
    // may overlap a region already checked, so every load stays in bounds.
    #if W == 16 && k == 1 && CPU != .ARM64 {
        while done < s.count {
            at := ifx back then max(s.count - done - 32, 0) else min(done, s.count - 32);
            mask := set_pair(s.data + at, 16, a, b, c, d, k, invert);
            if mask != 0 return at + (ifx back then 63 ^ leading_zeros(mask) else trailing_zeros(mask));
            done += 32;
        }
        return -1;
    }
    while s.count - done >= 4 * W {
        base := ifx back then s.count - done - 4 * W else done;
        p := s.data + base;
        m0 := set_mask(V, p, a, b, c, d, k, invert);
        m1 := set_mask(V, p + W, a, b, c, d, k, invert);
        m2 := set_mask(V, p + 2 * W, a, b, c, d, k, invert);
        m3 := set_mask(V, p + 3 * W, a, b, c, d, k, invert);
        if has_matches(m0 | m1 | m2 | m3) return base + group_offset(m0, m1, m2, m3, back);
        done += 4 * W;
    }
    while done < s.count {
        start := block_start(s.count, done, W, back);
        bits := to_bits(set_mask(V, s.data + start, a, b, c, d, k, invert));
        if bits != 0 return start + (ifx back then 63 ^ leading_zeros(bits) else trailing_zeros(bits));
        done += W;
    }
    return -1;
}
