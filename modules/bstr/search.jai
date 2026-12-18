// A search pattern that borrows its bytes. Construct it with [finder] and leave it unchanged.
// Both directions share the same pair of probe offsets.
Finder :: struct {
    needle: string;
    a, b: int;
    alphabet: u64;
    wide: bool;
}

// A prepared reverse search pattern. Construct with [finder_reverse].
FinderReverse :: Finder;

// Prepare a needle once for many inputs. The bytes must outlive the finder.
//
// ```jai
// f := finder("ERROR");
// assert(find(f, "one ERROR") == 4);
// assert(find(f, "ok") == -1);
// ```
finder :: (needle: string) -> Finder {
    if needle.count < 2 return .{ needle, 0, 0, 0, false };
    a, b := probe_pair(needle);
    wide := needle.count <= 32 && needle[a] != needle[b] && has_avx2();
    return .{ needle, a, b, alphabet_mask(needle), wide };
}

// Prepare a borrowed pattern for repeated [rfind] calls.
finder_reverse :: finder;

// Compare lengths and bytes, including NULs.
equal :: inline (a: string, b: string) -> bool {
    return a == b;
}

// Whether `s` starts with `prefix`. The empty prefix always matches.
starts_with_str :: inline (s: string, prefix: string) -> bool {
    return prefix.count <= s.count && string.{ prefix.count, s.data } == prefix;
}

// Whether `s` ends with `suffix`. The empty suffix always matches.
ends_with_str :: inline (s: string, suffix: string) -> bool {
    return suffix.count <= s.count && string.{ suffix.count, s.data + (s.count - suffix.count) } == suffix;
}

// Whether the needle occurs anywhere in the input.
contains_str :: inline (s: string, needle: string) -> bool {
    return find(s, needle) >= 0;
}

// First match in bytes, or -1. An empty needle matches at 0.
//
// ```jai
// assert(find("café menu", "menu") == 6);
// assert(find("abc", "") == 0);
// assert(find("abc", "d") == -1);
// ```
find :: inline (s: string, needle: string) -> int {
    return search_once(s, needle, false);
}

// Last match in bytes, or -1. An empty needle matches at `s.count`.
rfind :: inline (s: string, needle: string) -> int {
    return search_once(s, needle, true);
}

// Search with a prepared pattern. You can also pass a pointer to it.
find :: inline (f: Finder, s: string) -> int {
    return find(*f, s);
}

// Search backwards with a prepared pattern.
rfind :: inline (f: FinderReverse, s: string) -> int {
    return rfind(*f, s);
}

// Search with a pointer to a prepared pattern.
find :: inline (f: *Finder, s: string) -> int {
    return search_prepared(f, s, false);
}

// Search backwards with a pointer to a prepared pattern.
rfind :: inline (f: *FinderReverse, s: string) -> int {
    return search_prepared(f, s, true);
}

#scope_module

// The background-frequency ranks from memchr, via goose-bstr. Lower ranks
// indicate less frequent bytes. A bad prediction only costs a verification.
BYTE_RANK :: u8.[
    55, 52, 51, 50, 49, 48, 47, 46, 45, 103, 242, 66, 67, 229, 44, 43,
    42, 41, 40, 39, 38, 37, 36, 35, 34, 33, 56, 32, 31, 30, 29, 28,
    255, 148, 164, 149, 136, 160, 155, 173, 221, 222, 134, 122, 232, 202, 215, 224,
    208, 220, 204, 187, 183, 179, 177, 168, 178, 200, 226, 195, 154, 184, 174, 126,
    120, 191, 157, 194, 170, 189, 162, 161, 150, 193, 142, 137, 171, 176, 185, 167,
    186, 112, 175, 192, 188, 156, 140, 143, 123, 133, 128, 147, 138, 146, 114, 223,
    151, 249, 216, 238, 236, 253, 227, 218, 230, 247, 135, 180, 241, 233, 246, 244,
    231, 139, 245, 243, 251, 235, 201, 196, 240, 214, 152, 182, 205, 181, 127, 27,
    212, 211, 210, 213, 228, 197, 169, 159, 131, 172, 105, 80, 98, 96, 97, 81,
    207, 145, 116, 115, 144, 130, 153, 121, 107, 132, 109, 110, 124, 111, 82, 108,
    118, 141, 113, 129, 119, 125, 165, 117, 92, 106, 83, 72, 99, 93, 65, 79,
    166, 237, 163, 199, 190, 225, 209, 203, 198, 217, 219, 206, 234, 248, 158, 239,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
    255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
];

probe_pair :: (n: string) -> int, int {
    a := 0;
    b := n.count - 1;
    if n[b] == n[0] && n.count > 2 b -= 1;
    if BYTE_RANK[n[b]] < BYTE_RANK[n[a]] {
        a = b;
        b = 0;
    }
    // Bound setup even on multi-kilobyte patterns. Prefer distinct bytes.
    for i: 1..(ifx n.count > 34 then 32 else n.count - 2) {
        if n[i] == n[a] continue;
        if BYTE_RANK[n[i]] < BYTE_RANK[n[a]] {
            b = a;
            a = i;
        } else if n[b] == n[a] || BYTE_RANK[n[i]] < BYTE_RANK[n[b]] b = i;
    }
    return a, b;
}

load_word :: inline ($T: Type, p: *u8) -> T {
    value: T = ---;
    memcpy(*value, p, size_of(T));
    return value;
}

// Compare overlapping ends for short needles without unaligned typed loads.
matches_at :: inline (ptr: *u8, n: string) -> bool {
    size := n.count;
    if size > 32 return memcmp(ptr, n.data, size) == 0;
    return matches_short(ptr, n);
}

matches_short :: inline (ptr: *u8, n: string) -> bool {
    size := n.count;
    if size >= 16 {
        return (load_word(u64, ptr) ^ load_word(u64, n.data) |
            (load_word(u64, ptr + 8) ^ load_word(u64, n.data + 8)) |
            (load_word(u64, ptr + (size - 16)) ^ load_word(u64, n.data + (size - 16))) |
            (load_word(u64, ptr + (size - 8)) ^ load_word(u64, n.data + (size - 8)))) == 0;
    }
    if size >= 8 {
        return (load_word(u64, ptr) ^ load_word(u64, n.data) |
            (load_word(u64, ptr + (size - 8)) ^ load_word(u64, n.data + (size - 8)))) == 0;
    }
    if size >= 4 {
        return (load_word(u32, ptr) ^ load_word(u32, n.data) |
            (load_word(u32, ptr + (size - 4)) ^ load_word(u32, n.data + (size - 4)))) == 0;
    }
    return (load_word(u16, ptr) ^ load_word(u16, n.data) |
        (load_word(u16, ptr + (size - 2)) ^ load_word(u16, n.data + (size - 2)))) == 0;
}

search_once :: inline (s: string, n: string, $back: bool) -> int {
    if n.count > s.count return -1;
    if n.count == 0 return ifx back then s.count else 0;
    if n.count == 1 return ifx back then rfind_byte(s, n[0]) else find_byte(s, n[0]);
    first := ifx back then s.count - n.count else 0;
    if matches_at(s.data + first, n) return first;
    return search_interior(s, n, back);
}

search_interior :: (s: string, n: string, $back: bool) -> int {
    count := s.count - n.count + 1;
    if count < 16 return tiny_search(s, n, back);
    if count < 32 return two_blocks(s, n, 0, n.count - 1, back);
    // Search the closest starts before paying for pattern analysis.
    if n.count > 3 {
        at := probe_edge(s, n, back);
        if at >= 0 return at;
    }
    if n.count <= 3 || s.count < 128 return packed(s, n, 0, n.count - 1, back);
    a, b := probe_pair(n);
    // Building the skip table costs a complete pass over the pattern.
    if n.count >= LONG_NEEDLE && count / 8 >= n.count {
        f := Finder.{ n, a, b, alphabet_mask(n), false };
        return skip_windows(s, *f, back);
    }
    return packed(s, n, a, b, back);
}

search_prepared :: inline (f: *Finder, s: string, $back: bool) -> int {
    if f.needle.count > s.count return -1;
    n := f.needle;
    if n.count == 0 return ifx back then s.count else 0;
    if n.count == 1 return ifx back then rfind_byte(s, n[0]) else find_byte(s, n[0]);
    if n.count == s.count {
        if s[0] != n[0] return -1;
        return ifx matches_at(s.data, n) then 0 else -1;
    }
    if s.count - n.count < 31 {
        if s.count - n.count < 15 return tiny_search(s, n, back);
        return two_blocks(s, n, f.a, f.b, back);
    }
    #if CPU == .X64 && !back {
        if f.wide && s.count - n.count >= 63 return short_wide(s, n, f.a, f.b);
    }
    first := ifx back then s.count - n.count else 0;
    if matches_at(s.data + first, n) return first;
    if n.count >= LONG_NEEDLE return skip_windows(s, f, back);
    return packed(s, n, f.a, f.b, back);
}

LONG_NEEDLE :: 512;

// A bit can represent several bytes. A clear bit proves that no window
// containing that byte can be a match. The skip is most useful for long
// patterns with a small alphabet embedded in a binary file.
alphabet_mask :: (n: string) -> u64 {
    if n.count < LONG_NEEDLE return 0;
    mask: u64;
    for byte: n mask |= (cast(u64) 1) << (byte & 63);
    return mask;
}

skip_windows :: (s: string, f: *Finder, $back: bool) -> int {
    n := f.needle;
    count := s.count - n.count + 1;
    done := 0;
    misses := 0;
    while done < count {
        at := ifx back then count - 1 - done else done;
        edge := ifx back then at else at + n.count - 1;
        if (f.alphabet & ((cast(u64) 1) << (s[edge] & 63))) == 0 {
            done += n.count;
            misses = 0;
            continue;
        }
        if s[at] == n[0] && matches_at(s.data + at, n) return at;
        done += 1;
        misses += 1;
        if misses == 16 {
            if done >= count return -1;
            rest := ifx back then view(s, 0, s.count - done) else view(s, done, s.count);
            if rest.count - n.count < 15 {
                hit := tiny_search(rest, n, back);
                return ifx back || hit < 0 then hit else hit + done;
            }
            hit := packed(rest, n, f.a, f.b, back);
            return ifx back || hit < 0 then hit else hit + done;
        }
    }
    return -1;
}

probe_edge :: inline (s: string, n: string, $back: bool) -> int {
    count := s.count - n.count + 1;
    // Two-byte UTF-8 encodings in one script often share a leading byte.
    // Probe the next byte to reject more nonmatches in the first block.
    first := ifx (n[0] & 0xE0) == 0xC0 then 1 else 0;
    x := broadcast(u8x16, n[first]);
    y := broadcast(u8x16, n[n.count - 1]);
    // A nearby hit avoids computing the frequency ranks. A false positive
    // leaves the full search to the more selective pair below.
    upto := ifx count >= 128 then 128 else 16;
    done := 0;
    while done < upto {
        start := ifx back then count - 16 - done else done;
        p := s.data + start;
        bits := to_bits(pair_mask(u8x16, p + first, p + (n.count - 1), x, y));
        if bits != 0 {
            at := start + (ifx back then 63 - leading_zeros(bits) else trailing_zeros(bits));
            return ifx matches_at(s.data + at, n) then at else -1;
        }
        done += 16;
    }
    return -1;
}

// Between 16 and 31 candidate starts, two overlapping probes cover the
// input. Combine their bits so each position is verified at most once.
two_blocks :: inline (s: string, n: string, a: int, b: int, $back: bool) -> int {
    last := s.count - n.count - 15;
    p := s.data + a;
    q := s.data + b;
    first := eq(load(u8x16, p), broadcast(u8x16, n[a])) & eq(load(u8x16, q), broadcast(u8x16, n[b]));
    second := eq(load(u8x16, p + last), broadcast(u8x16, n[a])) & eq(load(u8x16, q + last), broadcast(u8x16, n[b]));
    bits := pair_bits(first, second, last);
    while bits != 0 {
        at := ifx back then 63 - leading_zeros(bits) else trailing_zeros(bits);
        if matches_at(s.data + at, n) return at;
        #if back bits &= ~((cast(u64) 1) << at);
        else bits &= bits - 1;
    }
    return -1;
}

tiny_search :: inline (s: string, n: string, $back: bool) -> int {
    last := s.count - n.count;
    for k: 0..last {
        i := ifx back then last - k else k;
        if s[i] == n[0] && s[i + n.count - 1] == n[n.count - 1] && matches_at(s.data + i, n) return i;
    }
    return -1;
}

// Scan 128 starts at a time with two probes. A third probe helps with
// early or frequent false positives. All loads leave room for the full needle.
short_wide :: no_inline (s: string, n: string, a: int, b: int) -> int #target_features "avx2" {
    count := s.count - n.count + 1;
    x := broadcast(u8x32, n[a]);
    y := broadcast(u8x32, n[b]);
    p := s.data + a;
    q := s.data + b;
    done := 0;
    while count - done >= 128 {
        m0 := pair_mask(u8x32, p + done, q + done, x, y);
        m1 := pair_mask(u8x32, p + done + 32, q + done + 32, x, y);
        m2 := pair_mask(u8x32, p + done + 64, q + done + 64, x, y);
        m3 := pair_mask(u8x32, p + done + 96, q + done + 96, x, y);
        if to_bits(m0 | m1 | m2 | m3) != 0 {
            // Check the first candidate before loading the block again.
            lo := to_bits(m0) | (to_bits(m1) << 32);
            hi := to_bits(m2) | (to_bits(m3) << 32);
            at := done + (ifx lo != 0 then trailing_zeros(lo) else 64 + trailing_zeros(hi));
            if matches_short(s.data + at, n) return at;
            // Only an isolated miss late in the scan keeps the two-probe loop.
            if done < 256 break;
            // Two set bits in different halves can share the same lane.
            if (lo != 0 && hi != 0) || ((lo | hi) & ((lo | hi) - 1)) != 0 break;
        }
        done += 128;
    }
    c := 0;
    if a == 0 || b == 0 {
        c = n.count - 1;
        if a == c || b == c c = 1;
    }
    z := broadcast(u8x32, n[c]);
    r := s.data + c;
    while done < count {
        start := block_start(count, done, 64, false);
        first := pair_mask(u8x32, p + start, q + start, x, y) & eq(load(u8x32, r + start), z);
        second := pair_mask(u8x32, p + start + 32, q + start + 32, x, y) & eq(load(u8x32, r + start + 32), z);
        if to_bits(first | second) == 0 {
            done += 64;
            continue;
        }
        bits := to_bits(first) | (to_bits(second) << 32);
        while bits != 0 {
            lane := trailing_zeros(bits);
            at := start + lane;
            if n.count <= 3 || matches_short(s.data + at, n) return at;
            bits &= bits - 1;
            if bits & (bits - 1) != 0 return packed_wide(s, n, a, b, false);
        }
        done += 64;
    }
    return -1;
}

packed :: no_inline (s: string, n: string, a: int, b: int, $back: bool) -> int {
    #if CPU == .X64 {
        if s.count - n.count >= 63 && has_avx2() {
            if !back && n.count >= 3 && n.count <= 32 return short_wide(s, n, a, b);
            return packed_wide(s, n, a, b, back);
        }
    }
    return packed_scan(u8x16, s, n, a, b, back);
}

packed_wide :: no_inline (s: string, n: string, a: int, b: int, $back: bool) -> int #target_features "avx2" {
    return packed_scan(u8x32, s, n, a, b, back);
}

// A set bit is a *start* where both sampled bytes agree. Constrain every
// load to positions at which the whole needle fits, including the last block.
pair_mask :: inline ($V: Type, p: *u8, q: *u8, x: V, y: V) -> Mask(u8, V.N) {
    return eq(load(V, p), x) & eq(load(V, q), y);
}

packed_scan :: inline ($V: Type, s: string, n: string, a: int, b: int, $back: bool) -> int {
    W :: V.N;
    count := s.count - n.count + 1;
    x := broadcast(V, n[a]);
    y := broadcast(V, n[b]);
    p := s.data + a;
    q := s.data + b;
    done := 0;
    rejected := 0;
    #if back && W == 32 {
        // On a long reverse scan, align one probe stream to avoid split
        // cache-line loads. The first unaligned block covers the gap.
        if count >= 512 {
            shift := cast(int) ((cast(u64) (p + count)) & (W - 1));
            if shift != 0 {
                end := count - W;
                if to_bits(pair_mask(V, p + end, q + end, x, y)) == 0 done = shift;
            }
        }
    }
    while done < count {
        // The tail rechecks at most one block whose candidates already failed.
        start := block_start(count, done, W, back);
        // On short inputs the four-vector check can rescan more than it saves.
        if count - done >= 4 * W && count >= 512 {
            base := ifx back then start - 3 * W else start;
            m0 := pair_mask(V, p + base, q + base, x, y);
            m1 := pair_mask(V, p + base + W, q + base + W, x, y);
            m2 := pair_mask(V, p + base + 2 * W, q + base + 2 * W, x, y);
            m3 := pair_mask(V, p + base + 3 * W, q + base + 3 * W, x, y);
            if !has_matches(m0 | m1 | m2 | m3) {
                done += 4 * W;
                continue;
            }
        }
        bits := to_bits(pair_mask(V, p + start, q + start, x, y));
        while bits != 0 {
            lane := ifx back then 63 - leading_zeros(bits) else trailing_zeros(bits);
            at := start + lane;
            if matches_at(s.data + at, n) return at;
            #if back bits &= ~((cast(u64) 1) << lane);
            else bits &= bits - 1;
            rejected += 1;
            // Bound verification on adversarial text. First try a byte that
            // actually differs, then let Jacket's Two-Way search take over.
            if rejected == 4 && done < 128 {
                offset := 0;
                while n[offset] == s[at + offset] offset += 1;
                q = s.data + offset;
                y = broadcast(V, n[offset]);
                bits &= to_bits(eq(load(V, q + start), y));
            }
            if rejected >= 16 && (n.count > 128 || rejected * 16 > done) {
                if back return Search.find_last(s, n, start + W + n.count - 1);
                return Search.find(s, n, at + 1);
            }
        }
        done += W;
    }
    return -1;
}
