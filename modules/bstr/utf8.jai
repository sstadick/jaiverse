// Decode the first Unicode scalar as (codepoint, consumed bytes, valid).
// Malformed input consumes one maximal subpart and yields U+FFFD. Empty
// input yields (U+FFFD, 0, false).
//
// ```jai
// cp, width, ok := decode_utf8("\xE2\x82!");
// assert(cp == 0xFFFD && width == 2 && !ok);
// ```
decode_utf8 :: inline (s: string) -> int, int, bool {
    if s.count == 0 return REPLACEMENT, 0, false;
    if s[0] < 0x80 return s[0], 1, true;
    return decode_multibyte(s);
}

// Decode the last scalar or malformed subpart, with the same contract as [decode_utf8].
decode_last_utf8 :: (s: string) -> int, int, bool {
    if s.count == 0 return REPLACEMENT, 0, false;
    start := s.count - 1;
    if s[start] < 0x80 return s[start], 1, true;
    while start > 0 && s.count - start < 4 && (s[start] & 0xC0) == 0x80 start -= 1;
    cp, size, ok := decode_utf8(view(s, start, s.count));
    if start + size != s.count return REPLACEMENT, 1, false;
    return cp, size, ok;
}

// First scalar and consumed byte count, replacing malformed input with U+FFFD.
decode_utf8_lossy :: inline (s: string) -> int, int {
    cp, size, _ := decode_utf8(s);
    return cp, size;
}

// Last scalar and consumed byte count, replacing malformed input with U+FFFD.
decode_last_utf8_lossy :: inline (s: string) -> int, int {
    cp, size, _ := decode_last_utf8(s);
    return cp, size;
}

// Return (valid prefix length, error length). An error length of 0 means
// success, -1 means truncation, and 1 to 3 counts the malformed bytes.
//
// ```jai
// end, error := validate_utf8("ok\xE2\x82");
// assert(end == 2 && error == -1);
// end, error = validate_utf8("ok\xE2\x82!");
// assert(end == 2 && error == 2);
// ```
validate_utf8 :: (s: string) -> int, int {
    i := 0;
    if s.count >= 128 {
        i = find_non_ascii_byte(s);
        if i < 0 return s.count, 0;
        if s.count - i >= 128 && s[i] >= 0xC2 && s[i] <= 0xF4 {
            rest := view(s, i, s.count);
            i += valid_prefix(rest);
        }
    }
    while i < s.count {
        if s[i] < 0x80 {
            if s.count - i >= 8 && (load_word(u64, s.data + i) & 0x8080_8080_8080_8080) == 0 {
                skip := find_non_ascii_byte(view(s, i + 8, s.count));
                if skip < 0 break;
                i += 8 + skip;
            } else {
                i += 1;
                continue;
            }
        }
        _, size, ok := decode_multibyte(view(s, i, s.count));
        if !ok {
            cut := i + size == s.count && s[i] >= 0xC2 && s[i] <= 0xF4;
            return i, ifx cut then -1 else size;
        }
        i += size;
    }
    return s.count, 0;
}

// Whether the input is well-formed UTF-8. Empty input is valid.
is_utf8 :: (s: string) -> bool {
    _, error := validate_utf8(s);
    return error == 0;
}

// Find the first UTF-8 encoding of a Unicode scalar. Searching for U+FFFD
// matches only its actual three-byte encoding. A non-scalar argument is an error.
//
// ```jai
// assert(find_char("café", 0xE9) == 3);
// assert(find_char("\xFF", 0xFFFD) == -1);
// ```
find_char :: (s: string, cp: int) -> int {
    return search_char(s, cp, false);
}

// Last byte offset of the encoded Unicode scalar, or -1.
rfind_char :: (s: string, cp: int) -> int {
    return search_char(s, cp, true);
}

// A decoded scalar and its half-open byte range in the original input.
Char_Index :: struct {
    start, end, codepoint: int;
}

// A run of valid UTF-8 followed by one malformed subpart. Both strings
// borrow the input. The final chunk may have an empty invalid part.
Utf8_Chunk :: struct {
    valid, invalid: string;
}

// A cursor over Unicode scalar values.
Chars :: Cursor(Char_State);

// A cursor over [Char_Index] values.
Char_Indices :: Cursor(Index_State);

// A cursor over [Utf8_Chunk] values.
Utf8_Chunks :: Cursor(Chunk_State);

// Iterate codepoints, replacing each malformed subpart with one U+FFFD.
chars :: (s: string) -> Chars {
    return .{ .{ s } };
}

// Iterate codepoints with their original byte ranges.
//
// ```jai
// for ch: char_indices("aé\xFF") {
//     if ch.codepoint == 0xE9 assert(ch.start == 1 && ch.end == 3);
// }
// ```
char_indices :: (s: string) -> Char_Indices {
    return .{ .{ s, 0 } };
}

// Iterate valid runs and malformed subparts without allocating. There is
// no empty trailing chunk after a malformed subpart.
//
// ```jai
// for part: utf8_chunks("ok\xFF") {
//     assert(part.valid == "ok" && part.invalid == "\xFF");
// }
// ```
utf8_chunks :: (s: string) -> Utf8_Chunks {
    return .{ .{ s } };
}

// Consume one codepoint.
next :: inline (c: *Chars) -> int, bool {
    if c.rest.count == 0 return 0, false;
    first := c.rest[0];
    if first < 128 {
        c.rest.data += 1;
        c.rest.count -= 1;
        return first, true;
    }
    cp, size, _ := decode_multibyte(c.rest);
    c.rest.data += size;
    c.rest.count -= size;
    return cp, true;
}

// Consume one codepoint and its byte range.
next :: inline (c: *Char_Indices) -> Char_Index, bool {
    if c.pos == c.text.count return .{}, false;
    start := c.pos;
    cp, size := decode_utf8_lossy(view(c.text, start, c.text.count));
    c.pos += size;
    return .{ start, c.pos, cp }, true;
}

// Consume a valid run and its following malformed subpart.
next :: inline (c: *Utf8_Chunks) -> Utf8_Chunk, bool {
    s := c.rest;
    if s.count == 0 return .{}, false;
    end, error := validate_utf8(s);
    after := ifx error < 0 then s.count else end + error;
    c.rest = view(s, after, s.count);
    return .{ view(s, 0, end), view(s, end, after) }, true;
}

// Append valid UTF-8, replacing each malformed subpart with U+FFFD.
// The builder retains its existing contents and must not alias `s`.
to_str_lossy_into :: (s: string, out: *String_Builder) {
    for chunk: utf8_chunks(s) {
        append(out, chunk.valid);
        if chunk.invalid.count > 0 append(out, "�");
    }
}

// Return an owned UTF-8 copy. Free it even if `s` was valid.
//
// ```jai
// clean := to_str_lossy("ok\xE2\x82!");
// defer free(clean);
// assert(clean == "ok�!");
// ```
to_str_lossy :: (s: string) -> string {
    end, error := validate_utf8(s);
    if error == 0 return copy_string(s);
    return encode_text(s, end, false);
}

#scope_module
Unicode :: #import "Unicode";

REPLACEMENT :: 0xFFFD;

Char_State :: struct {
    rest: string;
}

Index_State :: struct {
    text: string;
    pos: int;
}

Chunk_State :: struct {
    rest: string;
}

// Reject invalid second bytes before consuming them. This determines where
// the next maximal subpart begins for overlong sequences and surrogates.
decode_multibyte :: inline (s: string) -> int, int, bool {
    lead := cast(int) s[0];
    if lead < 0xC2 || lead > 0xF4 || s.count < 2 return REPLACEMENT, 1, false;
    b := cast(int) s[1];
    if (b & 0xC0) != 0x80 return REPLACEMENT, 1, false;
    if lead < 0xE0 return ((lead & 31) << 6) | (b & 63), 2, true;
    if (lead == 0xE0 && b < 0xA0) || (lead == 0xED && b > 0x9F)
        || (lead == 0xF0 && b < 0x90) || (lead == 0xF4 && b > 0x8F) {
        return REPLACEMENT, 1, false;
    }
    if s.count < 3 || (s[2] & 0xC0) != 0x80 return REPLACEMENT, 2, false;
    tail := ((b & 63) << 6) | (s[2] & 63);
    if lead < 0xF0 return ((lead & 15) << 12) | tail, 3, true;
    if s.count < 4 || (s[3] & 0xC0) != 0x80 return REPLACEMENT, 3, false;
    return ((lead & 7) << 18) | (tail << 6) | (s[3] & 63), 4, true;
}

search_char :: inline (s: string, cp: int, $back: bool) -> int {
    assert(cp >= 0 && cp <= 0x10FFFF && (cp < 0xD800 || cp > 0xDFFF), "expected a Unicode scalar");
    bytes: [4] u8;
    encoded := string.{ bytes.count, bytes.data };
    Unicode.character_utf32_to_utf8(cast(u32) cp, *encoded);
    return ifx back then rfind(s, encoded) else find(s, encoded);
}

valid_prefix :: inline (s: string) -> int {
    #if CPU == .ARM64 {
        return neon_valid_prefix(s);
    } else {
        #if CPU == .X64 {
            if has_avx2() return valid_prefix_wide(s);
        }
        return valid_prefix_blocks(u8x16, s);
    }
}

valid_prefix_wide :: no_inline (s: string) -> int #target_features "avx2" {
    return valid_prefix_blocks(u8x32, s);
}

// The previous three bytes determine whether a lane must be a continuation.
// Start on a scalar boundary far enough into the input for those loads.
// Keep the checks in NEON registers until a single error test per block.
neon_valid_prefix :: no_inline (s: string) -> int {
    i := 0;
    while i < 3 {
        _, width, valid := decode_utf8(view(s, i, s.count));
        if !valid return i;
        i += width;
    }
    while s.count - i >= 16 {
        bytes := load(u8x16, s.data + i);
        prev1 := load(u8x16, s.data + i - 1);
        prev2 := load(u8x16, s.data + i - 2);
        prev3 := load(u8x16, s.data + i - 3);
        expected := ge(prev1, 0xC0) | ge(prev2, 0xE0) | ge(prev3, 0xF0);
        bad := expected ^ eq(bytes & 0xC0, 0x80);
        bad = bad | le(bytes - 0xC0, 1) | gt(bytes, 0xF4);
        bad = bad | (eq(prev1, 0xE0) & lt(bytes, 0xA0));
        bad = bad | (eq(prev1, 0xED) & ge(bytes, 0xA0));
        bad = bad | (eq(prev1, 0xF0) & lt(bytes, 0x90));
        bad = bad | (eq(prev1, 0xF4) & ge(bytes, 0x90));
        if any(bad) break;
        i += 16;
        if reduce_max(bytes) < 128 i += skip_ascii_groups(u8x16, view(s, i, s.count));
    }
    // The final lead may still be missing continuations. Let the scalar
    // decoder check the last code point again, even at the end of the input.
    i -= 1;
    while (s[i] & 0xC0) == 0x80 i -= 1;
    return i;
}

// Each leading byte requests one, two or three following continuation
// bytes. Carry the requests past the end of a block into the next one.
// Leave the first suspect block to the scalar decoder for error reporting.
valid_prefix_blocks :: inline ($V: Type, s: string) -> int {
    W :: V.N;
    LANES :: ((cast(u64) 1) << W) - 1;
    carry: u64;
    i := 0;
    while s.count - i > W {
        bytes := load(V, s.data + i);
        high := to_bits(ge(bytes, broadcast(V, 0x80)));
        if high == 0 && carry == 0 {
            i += W;
            i += skip_ascii_groups(V, view(s, i, s.count));
            continue;
        }
        lead := to_bits(ge(bytes, broadcast(V, 0xC0)));
        three := to_bits(ge(bytes, broadcast(V, 0xE0)));
        four := to_bits(ge(bytes, broadcast(V, 0xF0)));
        expected := carry | (lead << 1) | (three << 2) | (four << 3);
        if (high ^ lead) != (expected & LANES) break;

        // Exclude overlong encodings, surrogates and values above U+10FFFF.
        // The loop condition reserves a byte of lookahead for the last lane.
        second := load(V, s.data + i + 1);
        bad := le(bytes - broadcast(V, 0xC0), broadcast(V, 1)) | gt(bytes, broadcast(V, 0xF4));
        bad = bad | (eq(bytes, broadcast(V, 0xE0)) & lt(second, broadcast(V, 0xA0)));
        bad = bad | (eq(bytes, broadcast(V, 0xED)) & ge(second, broadcast(V, 0xA0)));
        bad = bad | (eq(bytes, broadcast(V, 0xF0)) & lt(second, broadcast(V, 0x90)));
        bad = bad | (eq(bytes, broadcast(V, 0xF4)) & ge(second, broadcast(V, 0x90)));
        if any(bad) break;
        i += W;
        carry = expected >> W;
    }
    // Recheck a code point that straddles the boundary, including truncation.
    if carry != 0 {
        i -= 1;
        while (s[i] & 0xC0) == 0x80 i -= 1;
    }
    return i;
}
