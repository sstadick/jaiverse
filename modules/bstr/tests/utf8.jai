#import "Basic";
#import "Extensions/Testing";
#import "bstr";
#import,file "support/shared.jai";

all_unicode_scalars_round_trip :: () {
    buf: [4] u8;
    batch: [4096] u8;
    used := 0;
    for cp: 0..0x10FFFF {
        if cp >= 0xD800 && cp <= 0xDFFF continue;
        encoded := string.{ buf.count, buf.data };
        U.character_utf32_to_utf8(cast(u32) cp, *encoded);
        value, size, valid := decode_utf8(encoded);
        assert(valid && size == encoded.count && value == cp);
        rev, width, ok := decode_last_utf8(encoded);
        assert(ok && width == encoded.count && rev == cp);
        if used + size > batch.count {
            assert(is_utf8(.{ used, batch.data }));
            used = 0;
        }
        memcpy(batch.data + used, encoded.data, size);
        used += size;
    }
    assert(is_utf8(.{ used, batch.data }));
} @test

utf8_block_boundaries :: () {
    check_boundaries();
    Simd.limit_vector_tier(.BASELINE);
    defer Simd.limit_vector_tier(.SVE);
    check_boundaries();
} @test

encoded_scalar_search :: () {
    for cp: int.[0, 0x7F, 0x80, 0x7FF, 0x800, 0xD7FF, 0xE000, 0xFFFF, 0x10000, 0x10FFFF, 0xFFFD] {
        encoded := U.character_utf32_to_utf8(cast(u32) cp);
        defer free(encoded);
        s := sprint("!\xFF%??%", encoded, encoded);
        defer free(s);
        expect_equal(find_char(s, cp), 2);
        expect_equal(rfind_char(s, cp), 4 + encoded.count);
        expect_equal(find_char("", cp), -1);
        expect_equal(rfind_char("", cp), -1);
    }
    expect_equal(find_char("\xFF�\xFE�", 0xFFFD), 1);
    expect_equal(rfind_char("\xFF�\xFE�", 0xFFFD), 5);
    expect_equal(rfind_char("\xFF", 0xFFFD), -1);
} @test

utf8_errors_and_valid_replacement :: () {
    expect(is_utf8("aé雪🦆�") && is_utf8(""));
    for bad: string.["\xED\xA0\x80", "\xF4\x90\x80\x80", "\xC0\x80", "\xE0\x80", "\xF0\x80", "\xFF"] {
        expect(!is_utf8(bad));
        start, len := validate_utf8(bad);
        expect(start == 0 && len == 1);
    }
    cp, width, ok := decode_utf8("");
    expect(cp == 0xFFFD && width == 0 && !ok);
    cp, width, ok = decode_last_utf8("");
    expect(cp == 0xFFFD && width == 0 && !ok);
    cp, width, ok = decode_utf8("�");
    expect(cp == 0xFFFD && width == 3 && ok);
    cp, width, ok = decode_utf8("\xE2\x98!");
    expect(cp == 0xFFFD && width == 2 && !ok);
    cp, width, ok = decode_last_utf8("a\xE2\x98");
    expect(cp == 0xFFFD && width == 2 && !ok);
    cp, width, ok = decode_last_utf8("é\x80");
    expect(cp == 0xFFFD && width == 1 && !ok);
    cp, width = decode_utf8_lossy("🦆");
    expect(cp == 0x1F986 && width == 4);
    cp, width = decode_last_utf8_lossy("xé");
    expect(cp == 0xE9 && width == 2);
    end, error := validate_utf8("ok\xF0\x90\x80");
    expect(end == 2 && error == -1);
    end, error = validate_utf8("ok\xF0\x90!");
    expect(end == 2 && error == 2);
    check_owned(to_str_lossy("a\xE2\x98!\xED\xA0\x80"), "a�!���");
    check_owned(to_str_lossy("\xFF🦆\xF0\x9F🦆"), "�🦆�🦆");
    check_owned(escape_bytes("\xFF🦆\xF0\x9F🦆"), "\\xFF🦆\\xF0\\x9F🦆");
    original := "café";
    owned := to_str_lossy(original);
    defer free(owned);
    expect(owned == original && owned.data != original.data);
} @test

text_cursors_retain_original_ranges :: () {
    s := "aé\xE2\x98!";
    offsets := int.[0, 1, 3, 5, 6];
    scalars := int.[97, 233, 0xFFFD, 33];
    visited := 0;
    for part, i: char_indices(s) {
        expect(part.start == offsets[i] && part.end == offsets[i + 1]);
        expect_equal(part.codepoint, scalars[i]);
        visited += 1;
    }
    expect_equal(visited, 4);
    for cp, i: chars(s) {
        expect_equal(cp, scalars[i]);
        visited -= 1;
    }
    expect_equal(visited, 0);
    valid := string.["a", "!", "é"];
    invalid := string.["\xE2\x98", "\xFF", ""];
    for chunk, i: utf8_chunks("a\xE2\x98!\xFFé") {
        expect_equal(chunk.valid, valid[i]);
        expect_equal(chunk.invalid, invalid[i]);
        visited += 1;
    }
    expect_equal(visited, 3);
    for chunk: utf8_chunks("") expect(false);
    for cp: chars("") expect(false);
    for part: char_indices("") expect(false);

    writable := copy_string("a☃\xE2\x98!");
    defer free(writable);
    reverse_chars(writable);
    expect_equal(writable, "!\xE2\x98☃a");
} @test

unicode_fields_and_trimming :: () {
    expect_equal(trim("\x0B\x0C \xFF雪　\n"), "\xFF雪");
    expect_equal(trim("\xFF x \xFF"), "\xFF x \xFF");
    expect_equal(trim_start(" x "), "x ");
    expect_equal(trim_end(" x　"), " x");
    is_separator: Predicate = separator;
    expect_equal(trim_with("\xE2\x98x\xFF", is_separator), "x");
    expect_equal(trim_start_with(",abc,", separator), "abc,");
    expect_equal(trim_end_with(",abc,", separator), ",abc");
    expect(!is_whitespace(0x200B) && !is_whitespace(0xFEFF));
    check_parts(fields(" \x0Bα \xFF　beta\r\n"), .["α", "\xFF", "beta"]);
    check_parts(fields_with(",a\xE2\x98b,,", is_separator), .["a", "b"]);
    check_parts(fields(" 　\t"), .[]);
    check_parts(fields(""), .[]);
    check_parts(fields_with(",,,", separator), .[]);
    check_parts(fields_with("no delimiter", separator), .["no delimiter"]);
} @test

#scope_file
U :: #import "Unicode";
Simd :: #import "Extensions/SIMD";

// A scalar reference that preserves the distinction between a malformed
// subpart and an otherwise valid sequence cut off at the end of the input.
check_validation :: (s: string) {
    first, error := validate_utf8(s);
    i := 0;
    while i < s.count {
        _, width, valid := decode_utf8(.{ s.count - i, s.data + i });
        if !valid {
            partial := i + width == s.count && s[i] >= 0xC2 && s[i] <= 0xF4;
            assert(first == i && error == (ifx partial then -1 else width));
            return;
        }
        i += width;
    }
    assert(first == s.count && error == 0);
}

check_boundaries :: () {
    buf: [448] u8;
    // Keep the first scalar non-ASCII to exercise the full vector loop.
    for distance: -3..3 {
        for boundary: int.[16, 32, 64, 128, 256, 320] {
            for sample: string.["é雪🦆", "\xE2\x82!", "\xF0\x9F\x92!", "\x80", "🦆\xFF", "雪\xC2"] {
                memset(buf.data, 97, buf.count);
                memcpy(buf.data, "é".data, 2);
                pos := boundary + distance;
                memcpy(buf.data + pos, sample.data, sample.count);
                check_validation(.{ buf.count, buf.data });
                for cut: 0..sample.count check_validation(.{ pos + cut, buf.data });
            }
        }
    }
    // Exhaust lead/second byte pairs at both fixed-width boundaries and
    // the boundaries after each possible length of the NEON scalar prefix.
    for prefix: string.["é", "éa", "🦆", "é雪", "é🦆"] {
        memset(buf.data, 97, buf.count);
        memcpy(buf.data, prefix.data, prefix.count);
        edge := ifx prefix.count == 2 then 32 else 32 + prefix.count;
        buf[edge + 1] = 0x80;
        buf[edge + 2] = 0x80;
        for lead: 0xC0..0xFF {
            buf[edge - 1] = cast(u8) lead;
            for second: 0..255 {
                buf[edge] = cast(u8) second;
                check_validation(.{ 160, buf.data });
            }
        }
    }
}

separator :: (cp: int) -> bool {
    return cp == #char "," || cp == 0xFFFD;
}
