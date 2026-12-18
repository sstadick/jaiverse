#import "Basic";
#import "Extensions/Testing";
#import "bstr";

search_binary_inputs :: () {
    expect(equal("", ""));
    expect(equal("a\0\xFF", "a\0\xFF"));
    expect(!equal("a\0\xFF", "a\0"));
    expect(!equal("a\0\xFF", "a\0\xFE"));
    expect(contains_str("a\0\xFF", "\0\xFF"));
    expect(!contains_str("", "a"));
    expect(starts_with_str("a\0b", "a\0"));
    expect(starts_with_str("", ""));
    expect(!starts_with_str("a", "ab"));
    expect(ends_with_str("a\0b", "\0b"));
    expect(ends_with_str("a", ""));
    expect(!ends_with_str("a", "ba"));
    expect_equal(find_byte("\0x\0", 0), 0);
    expect_equal(rfind_byte("\0x\0", 0), 2);
    expect_equal(find_byteset("ab\xFFx", "x\xFF"), 2);
    expect_equal(rfind_byteset("ab\xFFx", "x\xFF"), 3);
    expect_equal(find_not_byteset("aaab", "a"), 3);
    expect_equal(rfind_not_byteset("baaa", "a"), 0);
    expect_equal(find_byteset("abc", ""), -1);
    expect_equal(find_not_byteset("abc", ""), 0);
    expect_equal(rfind_not_byteset("abc", ""), 2);
    expect_equal(rfind_not_byteset("", ""), -1);

    n := "a\0b";
    f := finder(n);
    r := finder_reverse(n);
    expect(f.needle.data == n.data && r.needle.data == n.data);
    expect_equal(find(f, "xxa\0ba\0b"), 2);
    expect_equal(rfind(r, "xxa\0ba\0b"), 5);
    expect_equal(find(*f, "other"), -1);
    expect_equal(rfind(*r, "other"), -1);
} @test

every_short_binary_pattern :: () {
    haystack: [8] u8;
    needle: [5] u8;
    for hlen: 0..haystack.count {
        for hbits: 0..(1 << hlen) - 1 {
            for i: 0..hlen - 1 haystack[i] = cast(u8) ((hbits >> i) & 1);
            for nlen: 0..needle.count {
                for nbits: 0..(1 << nlen) - 1 {
                    for i: 0..nlen - 1 needle[i] = cast(u8) ((nbits >> i) & 1);
                    check_search(.{ hlen, haystack.data }, .{ nlen, needle.data });
                }
            }
        }
    }
} @test

pending_byte_matches_in_both_directions :: () {
    buf: [400] u8;
    for len: int.[0, 1, 15, 16, 31, 32, 33, 47, 63, 64, 65, 127, 128, 129, 303] {
        for stride: int.[1, 2, 5, 31, 32, 33, 64, 512] {
            h := string.{ len, buf.data + (len % 32) };
            for i: 0..len - 1 h[i] = ifx (i + 2) % stride == 0 then 0 else 255;
            check_search(h, "\0");
            check_search(h, "\xFF");
        }
    }
} @test

byte_search_at_every_alignment :: () {
    check_byte_lanes();
} @test

#if OS == .LINUX || OS == .MACOS {
    P :: #import "POSIX";

    // Protect both the haystack and the needle. A vector load crossing the
    // selected boundary faults even when its out-of-bounds lanes are ignored.
    guarded_search_inputs :: () {
        page := P.sysconf(P._SC_PAGESIZE);
        assert(page >= 1024);
        bytes := cast(P.size_t) (5 * page);
        memory := P.mmap(null, bytes, P.PROT_NONE, P.MAP_PRIVATE | P.MAP_ANONYMOUS, -1, 0);
        assert(memory != P.MAP_FAILED);
        defer P.munmap(memory, bytes);
        hpage := (cast(*u8) memory) + page;
        npage := hpage + 2 * page;
        for p: (*u8).[hpage, npage] {
            assert(P.mprotect(p, cast(P.size_t) page, P.PROT_READ | P.PROT_WRITE) == 0);
        }
        memset(hpage, 97, page);
        for edge: int.[0, 1] {
            for len: 0..320 {
                h := string.{ len, hpage + edge * (page - len) };
                assert(is_ascii(h));
                if len >= 2 {
                    h[0] = 0xC2;
                    h[1] = 0x80;
                    assert(is_utf8(h));
                    h[len - 1] = 0xF0;
                    assert(!is_utf8(h));
                    h[0] = 97;
                    h[1] = 97;
                    h[len - 1] = 97;
                }
                check_set(h, "b");
                check_set(h, "bc");
                check_set(h, "bcd");
                check_set(h, "bcde");
                check_set(h, "bcde\xFF");
                check_set(h, "a\0\x80\x7F\xFF");
                make_ascii_uppercase(h);
                make_ascii_lowercase(h);
                for width: int.[0, 1, 2, 3, 4, 7, 8, 15, 16, 17, 31, 32, 33, 129] {
                    n := string.{ width, npage + edge * (page - width) };
                    if width > 0 {
                        memset(n.data, 97, width);
                        n[width / 2] = 98;
                    }
                    check_search(h, n);
                    if width > 0 && width <= len {
                        at := ifx edge == 1 then len - width else 0;
                        h[at + width / 2] = 98;
                        check_search(h, n);
                        h[at + width / 2] = 97;
                    }
                }
            }
        }
    } @test
}

portable_scans_agree_with_scalar :: () {
    Simd.limit_vector_tier(.BASELINE);
    defer Simd.limit_vector_tier(.SVE);
    check_byte_lanes();
    check_patterns();
    check_windows();
} @test

overlapping_tails_and_false_candidates :: () {
    check_patterns();
    check_windows();
} @test

random_search_against_scalar :: () {
    state: u64 = 0xB57;
    hbuf: [1056] u8;
    nbuf: [530] u8;
    for trial: 0..3999 {
        alphabet := ifx trial % 3 == 0 then 2 else ifx trial % 3 == 1 then 7 else 256;
        h := string.{ random_value(*state) % 1025, hbuf.data + (trial % 32) };
        n := string.{ random_value(*state) % 514, nbuf.data + (trial % 16) };
        for *byte: h byte.* = cast(u8) (random_value(*state) % alphabet);
        for *byte: n byte.* = cast(u8) (random_value(*state) % alphabet);
        if trial % 2 == 0 && n.count <= h.count {
            at := random_value(*state) % (h.count - n.count + 1);
            memcpy(n.data, h.data + at, n.count);
        }
        check_search(h, n);
        check_set(h, n);
    }
} @test

all_bytes_and_duplicate_members :: () {
    buf: [512] u8;
    for i: 0..255 {
        buf[i] = cast(u8) i;
        buf[i + 256] = cast(u8) (255 - i);
    }
    h := string.{ 512, buf.data };
    for n: 0..256 check_set(h, string.{ n, buf.data });
    check_set(h, h);
    // Neither edge matches set[0]. The whole alphabet still matches both.
    check_set("\xFFtest\x80", h);
    check_set(h, "\0\0\x80\x80\xFF\xFF");
    check_set(h, "\0\x80\xff\x7f");
} @test

large_sets_distinguish_each_bit_and_lane :: () {
    // Exercise both halves of a 256-bit table. The other bytes share the
    // same bit within a row, the same row, or the same index in the other half.
    buf: [128] u8;
    for value: 0..255 {
        b := cast(u8) value;
        others := u8.[b ^ 128, b ^ 8, b ^ 1, b ^ 2, b ^ 4, b ^ 128];
        only: [5] u8;
        memset(only.data, b, only.count);
        for lane: 0..15 {
            h := string.{ 81 + lane, buf.data + (value & 31) };
            for *byte, i: h byte.* = others[i % others.count];
            h[32 + lane] = b;
            check_set(h, string.{ only.count, only.data });
            check_set(h, string.{ others.count, others.data });
        }
    }
} @test

byte_matches_across_full_and_empty_blocks :: () {
    buf: [320] u8;
    for pad: 0..15 {
        for tail: int.[0, 1, 15, 16, 31, 32, 63] {
            h := string.{ 192 + tail, buf.data + pad };
            memset(h.data, 0, h.count);
            memset(h.data + 64, 255, 64);
            check_search(h, "\xFF");
            check_search(h, "\0");
            h[0] = 255;
            h[63] = 255;
            h[128] = 255;
            h[h.count - 1] = 255;
            check_search(h, "\xFF");
        }
    }
} @test

#scope_file
Simd :: #import "Extensions/SIMD";

random_value :: (state: *u64) -> int {
    state.* = state.* * 6364136223846793005 + 1442695040888963407;
    return cast(int) (state.* >> 32);
}

naive :: (h: string, n: string, back: bool) -> int {
    for i: 0..h.count - n.count {
        at := ifx back then h.count - n.count - i else i;
        if string.{ n.count, h.data + at } == n return at;
    }
    return -1;
}

check_search :: (h: string, n: string) {
    first := naive(h, n, false);
    last := naive(h, n, true);
    f := finder(n);
    r := finder_reverse(n);
    assert(find(h, n) == first && find(*f, h) == first, "forward mismatch, lengths %, %", h.count, n.count);
    assert(rfind(h, n) == last && rfind(*r, h) == last, "reverse mismatch, lengths %, %", h.count, n.count);
    for back: bool.[false, true] {
        remaining := h;
        start := 0;
        matches := ifx back then rfind_iter(h, n) else find_iter(h, n);
        while true {
            at, ok := next(*matches);
            want := naive(remaining, n, back);
            assert(ok == (want >= 0));
            if !ok break;
            assert(at == start + want);
            if remaining.count == 0 break;
            if back remaining.count = ifx n.count == 0 then at - 1 else at;
            else {
                start = at + max(1, n.count);
                if start > h.count break;
                remaining = .{ h.count - start, h.data + start };
            }
        }
        _, extra := next(*matches);
        assert(!extra);
    }
}

check_set :: (h: string, set: string) {
    table: [256] bool;
    for b: set table[b] = true;
    first, last, outside, last_outside := -1, -1, -1, -1;
    for b, i: h {
        if table[b] {
            if first < 0 first = i;
            last = i;
        } else {
            if outside < 0 outside = i;
            last_outside = i;
        }
    }
    assert(find_byteset(h, set) == first);
    assert(rfind_byteset(h, set) == last);
    assert(find_not_byteset(h, set) == outside);
    assert(rfind_not_byteset(h, set) == last_outside);
}

check_byte_lanes :: () {
    buf: [544] u8;
    // Exercise dispatch at 160, the second group of four AVX2 loads at
    // 288 and a longer scan with a partial final block.
    for len: int.[
        0, 1, 2, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129,
        159, 160, 161, 191, 287, 288, 289, 511, 512, 513,
    ] {
        for pad: 0..31 {
            h := string.{ len, buf.data + pad };
            memset(buf.data, 255, buf.count);
            memset(h.data, 65, len);
            for hit: -1..len - 1 {
                if hit >= 0 h[hit] = 255;
                assert(memchr(255, h) == hit && memrchr(255, h) == hit);
                assert(memchr2(0, 255, h) == hit && memrchr2(0, 255, h) == hit);
                assert(memchr3(0, 127, 255, h) == hit && memrchr3(0, 127, 255, h) == hit);
                assert(find_non_ascii_byte(h) == hit && is_ascii(h) == (hit < 0));
                assert(find_byteset(h, "\xFFabc") == hit && rfind_byteset(h, "\xFFabc") == hit);
                for set: string.["A", "A\0", "A\x80\0", "ABCD"] {
                    assert(find_not_byteset(h, set) == hit && rfind_not_byteset(h, set) == hit);
                }
                if hit >= 0 h[hit] = 65;
            }
        }
    }
}

check_patterns :: () {
    buf: [1536] u8;
    for n: string.["qzb", "qbq", "\xFFb\xFF", "\0\0\xDD\xDD\0", "zzazza", "ababababaaa"] {
        for at: int.[-1, 0, 1, 15, 31, 32, 63, 64, 127, 511, 1023, 1024, 1200 - n.count] {
            h := string.{ 1200, buf.data };
            for i: 0..h.count - 1 h[i] = n[i % n.count];
            for i: 0..h.count / n.count - 1 h[i * n.count + n.count / 2] ^= 1;
            if at >= 0 memcpy(h.data + at, n.data, n.count);
            check_search(h, n);
        }
    }
    // Early and late false candidates must not hide a hit in the same
    // lane of the upper mask or in a later block.
    for n: string.["xyz", "не", "0123456789abcdef0123456789abcdef"] {
        f := finder(n);
        for bad: int.[0, 7, 63, 64, 127, 128, 191, 256, 263, 319, 320, 383] {
            for gap: int.[32, 64, 65, 96, 127, 128, 257] {
                h := string.{ 800, buf.data };
                memset(h.data, 0, h.count);
                h[bad + f.a] = n[f.a];
                h[bad + f.b] = n[f.b];
                check_search(h, n);
                memcpy(h.data + bad + gap, n.data, n.count);
                check_search(h, n);
            }
        }
    }
    needle: [513] u8;
    for size: int.[2, 3, 4, 7, 8, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 255, 256, 257, 513] {
        n := string.{ size, needle.data };
        for i: 0..size - 1 n[i] = cast(u8) (i % 7);
        for offset: 0..160 {
            h := string.{ offset + size, buf.data + (offset % 32) };
            memset(h.data, 255, offset);
            memcpy(h.data + offset, n.data, size);
            check_search(h, n);
            h[size + offset - 1] ^= 128;
            check_search(h, n);
        }
        memset(n.data, 97, size);
        n[size / 2] = 98;
        h := string.{ buf.count, buf.data };
        memset(h.data, 97, h.count);
        check_search(h, n);
        memcpy(h.data + 65, n.data, size);
        memcpy(h.data + h.count - size - 5, n.data, size);
        check_search(h, n);
    }
}

check_windows :: () {
    buf: [20000] u8;
    pattern: [2048] u8;
    for size: int.[511, 512, 513, 2048] {
        n := string.{ size, pattern.data };
        for i: 0..size - 1 n[i] = cast(u8) (i % 7);
        // One exact skip and 16 false positives leave fewer than 16 starts.
        // Exercise both the local offset and its conversion to a global one.
        for tail: 1..15 {
            s := string.{ 2 * size + 15 + tail, buf.data };
            memset(s.data, 64, s.count);
            s[size - 1] = 255;
            s[s.count - size] = 255;
            check_search(s, n);
            memcpy(s.data + s.count - size, n.data, size);
            check_search(s, n);
            memset(s.data, 64, s.count);
            s[s.count - size] = 255;
            memcpy(s.data, n.data, size);
            check_search(s, n);
        }
        for pad: 0..31 {
            // Walk across both edges of an exact skip, including a short tail.
            h := string.{ 9 * size + pad, buf.data + pad };
            memset(h.data, 255, h.count);
            at := size - 16 + pad;
            memcpy(h.data + at, n.data, size);
            memcpy(h.data + h.count - size - at, n.data, size);
            check_search(h, n);
        }

        h := string.{ 9 * size + 1, buf.data };
        // 64 and 0 collide in the alphabet mask. After one skip this forces
        // the full search to take over on a smaller view in both directions.
        memset(h.data, 64, h.count);
        h[size - 1] = 255;
        h[h.count - size] = 255;
        check_search(h, n);
        memcpy(h.data + 3 * size + 5, n.data, size);
        check_search(h, n);

        // A dense run of true probe pairs with a mismatch in the middle.
        memset(h.data, 97, h.count);
        memset(n.data, 97, n.count);
        n[size / 2] = 98;
        check_search(h, n);
        h[4 * size] = 98;
        check_search(h, n);
    }
}
