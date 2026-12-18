// First byte with its high bit set, or -1 for all-ASCII input.
find_non_ascii_byte :: (s: string) -> int {
    #if CPU == .X64 {
        if s.count >= 128 && has_avx2() return non_ascii_wide(s);
    }
    return non_ascii_blocks(u8x16, s);
}

// Whether every byte is in 0..127, including embedded NULs.
is_ascii :: inline (s: string) -> bool {
    return find_non_ascii_byte(s) < 0;
}

// Change ASCII A-Z to a-z in place. Only pass writable storage.
make_ascii_lowercase :: (s: string) {
    ascii_case(s, s, #char "A");
}

// Change ASCII a-z to A-Z in place. Only pass writable storage.
make_ascii_uppercase :: (s: string) {
    ascii_case(s, s, #char "a");
}

// Owned copy with only ASCII letters lowercased.
to_ascii_lowercase :: (s: string) -> string {
    out := alloc_string(s.count);
    ascii_case(out, s, #char "A");
    return out;
}

// Owned copy with only ASCII letters uppercased.
to_ascii_uppercase :: (s: string) -> string {
    out := alloc_string(s.count);
    ascii_case(out, s, #char "a");
    return out;
}

// Reverse bytes in place. This can break UTF-8. Pass writable storage.
reverse_bytes :: (s: string) {
    for i: 0..s.count / 2 - 1 {
        j := s.count - 1 - i;
        byte := s[i];
        s[i] = s[j];
        s[j] = byte;
    }
}

// Reverse Unicode scalars in place on writable storage. Preserve the bytes
// within each malformed subpart. Combining marks move independently.
//
// ```jai
// data := copy_string("a雪\xE2\x82!");
// defer free(data);
// reverse_chars(data);
// assert(data == "!\xE2\x82雪a");
// ```
reverse_chars :: (s: string) {
    i := 0;
    while i < s.count {
        if s[i] < 128 {
            i += 1;
            continue;
        }
        _, size, _ := decode_multibyte(view(s, i, s.count));
        reverse_bytes(view(s, i, i + size));
        i += size;
    }
    reverse_bytes(s);
}

// Append up to `n` replacements and all unmatched bytes to `out`. The builder
// must not alias the inputs. A zero limit appends the original bytes.
replacen_into :: (s: string, needle: string, replacement: string, n: int, out: *String_Builder) {
    assert(n >= 0);
    start := 0;
    if n > 0 {
        for at, i: find_iter(s, needle) {
            append(out, view(s, start, at));
            append(out, replacement);
            start = at + needle.count;
            if i == n - 1 break;
        }
    }
    append(out, view(s, start, s.count));
}

// Append the replaced bytes without clearing the builder. Inputs must not alias it.
replace_into :: (s: string, needle: string, replacement: string, out: *String_Builder) {
    replacen_into(s, needle, replacement, UNLIMITED, out);
}

// Owned result of replacing up to `n` non-overlapping occurrences.
// A negative replacement limit is an error.
replacen :: (s: string, needle: string, replacement: string, n: int) -> string {
    assert(n >= 0);
    if n == 0 || needle.count > s.count || needle == replacement return copy_string(s);
    if needle.count == 1 return replace_byte(s, needle, replacement, n);
    capacity := s.count;
    extra := replacement.count - needle.count;
    if extra > 0 && needle.count == 0 {
        hits := min(s.count + 1, n);
        assert(hits <= (UNLIMITED - capacity) / extra, "replacement is too long");
        capacity += hits * extra;
    }
    out := alloc_string(capacity);
    used := 0;
    start := 0;
    for at, i: find_iter(s, needle) {
        write_bytes(*out, *used, view(s, start, at));
        write_bytes(*out, *used, replacement);
        start = at + needle.count;
        if i == n - 1 break;
    }
    write_bytes(*out, *used, view(s, start, s.count));
    out.count = used;
    return out;
}

// Owned result of replacing every non-overlapping occurrence. An empty
// needle inserts the replacement at each byte boundary.
//
// ```jai
// joined := replace("a\0b\0c", "\0", " / ");
// defer free(joined);
// assert(joined == "a / b / c");
// ```
replace :: (s: string, needle: string, replacement: string) -> string {
    return replacen(s, needle, replacement, UNLIMITED);
}

// Repeat `s` into a single owned allocation. The count must be nonnegative
// and the final size must fit in an int.
repeatn :: (s: string, n: int) -> string {
    assert(n >= 0);
    if n == 0 || s.count == 0 return alloc_string(0);
    assert(n <= UNLIMITED / s.count, "repeated string is too long");
    out := alloc_string(s.count * n);
    memcpy(out.data, s.data, s.count);
    filled := s.count;
    while filled < out.count {
        size := min(filled, out.count - filled);
        memcpy(out.data + filled, out.data, size);
        filled += size;
    }
    return out;
}

// Escape bytes into an owned UTF-8 string. Valid non-ASCII scalars stay
// intact. ASCII space and malformed bytes use uppercase hexadecimal.
//
// ```jai
// escaped := escape_bytes("a \xFF\n");
// defer free(escaped);
// assert(escaped == "a\\x20\\xFF\\n");
// restored := unescape_bytes(escaped);
// defer free(restored);
// assert(restored == "a \xFF\n");
// ```
escape_bytes :: (s: string) -> string {
    return encode_text(s, 0, true);
}

// Decode `\0`, `\t`, `\n`, `\r`, `\\` and `\xHH` into owned bytes.
// Unknown and incomplete escapes stay literal, including the byte that
// caused a hexadecimal escape to fail.
unescape_bytes :: (s: string) -> string {
    out := alloc_string(s.count);
    i := 0;
    used := 0;
    while i < s.count {
        start := i;
        b := s[i];
        i += 1;
        if b == #char "\\" && i < s.count {
            escaped := s[i];
            i += 1;
            if escaped == {
                case #char "0"; b = 0;
                case #char "t"; b = 9;
                case #char "n"; b = 10;
                case #char "r"; b = 13;
                case #char "\\"; b = #char "\\";
                case #char "x";
                    value := 0;
                    digits := 0;
                    while digits < 2 && i < s.count {
                        digit := hex_digit(s[i]);
                        i += 1;
                        if digit < 0 break;
                        value = 16 * value + digit;
                        digits += 1;
                    }
                    if digits != 2 {
                        memcpy(out.data + used, s.data + start, i - start);
                        used += i - start;
                        continue;
                    }
                    b = cast(u8) value;
                case;
                    out[used] = #char "\\";
                    used += 1;
                    b = escaped;
            }
        }
        out[used] = b;
        used += 1;
    }
    out.count = used;
    return out;
}

#scope_module
hex_digit :: inline (b: u8) -> int {
    if b >= #char "0" && b <= #char "9" return b - #char "0";
    lower := b | 32;
    if lower >= #char "a" && lower <= #char "f" return lower - #char "a" + 10;
    return -1;
}

non_ascii_wide :: no_inline (s: string) -> int #target_features "avx2" {
    return non_ascii_blocks(u8x32, s);
}

non_ascii_blocks :: inline ($V: Type, s: string) -> int {
    W :: V.N;
    i := skip_ascii_groups(V, s);
    while s.count - i >= W {
        bits := to_bits(ge(load(V, s.data + i), broadcast(V, 128)));
        if bits != 0 return i + trailing_zeros(bits);
        i += W;
    }
    while i < s.count {
        if s[i] >= 128 return i;
        i += 1;
    }
    return -1;
}

ascii_case :: (dest: string, src: string, $first: u8) {
    #if CPU == .X64 {
        if src.count >= 128 && has_avx2() {
            ascii_case_wide(dest, src, first);
            return;
        }
    }
    ascii_case_blocks(u8x16, dest, src, first);
}

ascii_case_wide :: no_inline (dest: string, src: string, $first: u8) #target_features "avx2" {
    ascii_case_blocks(u8x32, dest, src, first);
}

ascii_case_blocks :: inline ($V: Type, dest: string, src: string, $first: u8) {
    i := 0;
    while src.count - i >= V.N {
        bytes := load(V, src.data + i);
        // Wrapping subtraction maps exactly one alphabet into 0..25.
        letters := le(bytes - broadcast(V, first), broadcast(V, 25));
        store(select(letters, bytes ^ broadcast(V, 32), bytes), dest.data + i);
        i += V.N;
    }
    while i < src.count {
        b := src[i];
        dest[i] = ifx b >= first && b <= first + 25 then b ^ 32 else b;
        i += 1;
    }
}

// Keep an owned result contiguous. A builder would need to copy the partial
// result into a second allocation just before returning it to the caller.
grow_output :: (out: *string, used: int, extra: int) {
    assert(extra <= UNLIMITED - used, "output is too large");
    capacity := used + extra;
    growth := max(64, out.count / 2);
    if growth <= UNLIMITED - out.count capacity = max(capacity, out.count + growth);
    data := cast(*u8) realloc(out.data, capacity, out.count);
    assert(data != null);
    out.* = .{ capacity, data };
}

// Escaping consumes bad input one byte at a time. Lossy conversion consumes
// an entire malformed subpart and emits one replacement character for it.
encode_text :: (s: string, start: int, $escape: bool) -> string {
    hex :: "0123456789ABCDEF";
    if s.count == 0 return alloc_string(0);
    assert(s.count <= UNLIMITED - 3);
    out := alloc_string(s.count + 3);
    if start > 0 memcpy(out.data, s.data, start);
    i := start;
    used := start;
    while i < s.count {
        b := s[i];
        #if escape if out.count - used < 4 grow_output(*out, used, 4);
        if b >= 128 {
            _, width, ok := decode_multibyte(view(s, i, s.count));
            if ok {
                out[used] = b;
                out[used + 1] = s[i + 1];
                if width >= 3 out[used + 2] = s[i + 2];
                if width == 4 out[used + 3] = s[i + 3];
                used += width;
                i += width;
                continue;
            }
            #if !escape {
                // Keep enough room for the unchanged remainder. Only an
                // invalid sequence can make the result longer than that.
                needed := s.count - i + (3 - width);
                if out.count - used < needed grow_output(*out, used, needed);
                out[used] = 0xEF;
                out[used + 1] = 0xBF;
                out[used + 2] = 0xBD;
                used += 3;
                i += width;
                continue;
            }
        }
        i += 1;
        #if escape {
            if b <= 0x20 || b >= 0x7F || b == #char "\\" {
                out[used] = #char "\\";
                if b == {
                    case 0; out[used + 1] = #char "0";
                    case 9; out[used + 1] = #char "t";
                    case 10; out[used + 1] = #char "n";
                    case 13; out[used + 1] = #char "r";
                    case #char "\\"; out[used + 1] = #char "\\";
                    case;
                        out[used + 1] = #char "x";
                        out[used + 2] = hex[b >> 4];
                        out[used + 3] = hex[b & 15];
                        used += 2;
                }
                used += 2;
                continue;
            }
        }
        out[used] = b;
        used += 1;
    }
    out.count = used;
    return out;
}


write_bytes :: inline (out: *string, used: *int, bytes: string) {
    if bytes.count > out.count - used.* grow_output(out, used.*, bytes.count);
    if bytes.count > 0 {
        copy_piece(out.data + used.*, bytes);
        used.* += bytes.count;
    }
}

// Constant-size copies for small pieces keep the replacement loop free of
// calls to the general memcpy routine. Overlap stays inside the piece.
copy_piece :: inline (dest: *u8, s: string) {
    n := s.count;
    if n > 16 memcpy(dest, s.data, n);
    else if n >= 8 {
        memcpy(dest, s.data, 8);
        memcpy(dest + (n - 8), s.data + (n - 8), 8);
    } else if n >= 4 {
        memcpy(dest, s.data, 4);
        memcpy(dest + (n - 4), s.data + (n - 4), 4);
    } else {
        dest[0] = s[0];
        dest[n / 2] = s[n / 2];
        dest[n - 1] = s[n - 1];
    }
}

// Reserve the exact size for a one-byte delimiter. Reuse the iterator's
// match mask, but omit per-piece growth checks and the final builder copy.
replace_byte :: (s: string, needle: string, replacement: string, limit: int) -> string {
    hits := min(limit, Search.count(s, needle[0]));
    if hits == 0 return copy_string(s);
    extra := replacement.count - 1;
    if extra > 0 assert(hits <= (UNLIMITED - s.count) / extra, "replacement is too long");
    out := alloc_string(s.count + hits * extra);
    used := 0;
    start := 0;
    c := find_iter(s, needle);
    for i: 1..hits {
        at, ok := next_byte_match(*c, false);
        assert(ok);
        if at > start {
            copy_piece(out.data + used, .{ at - start, s.data + start });
            used += at - start;
        }
        if replacement.count > 0 {
            copy_piece(out.data + used, replacement);
            used += replacement.count;
        }
        start = at + 1;
    }
    if start < s.count memcpy(out.data + used, s.data + start, s.count - start);
    return out;
}

// Skip complete groups of four ASCII vectors. Stop before any group that
// needs a closer look, including the final partial group.
skip_ascii_groups :: inline ($V: Type, s: string) -> int {
    W :: V.N;
    i := 0;
    while s.count - i >= 4 * W {
        p := s.data + i;
        combined := load(V, p) | load(V, p + W) | load(V, p + 2 * W) | load(V, p + 3 * W);
        #if CPU == .ARM64 {
            if reduce_max(combined) >= 128 break;
        } else {
            if to_bits(ge(combined, broadcast(V, 128))) != 0 break;
        }
        i += 4 * W;
    }
    return i;
}
