// Emit one line per input using the same format as tests/oracle/src/main.rs.
#import "Basic";
#import "bstr";
File :: #import "File";

hex_value :: (byte: u8) -> u8 {
    if byte <= #char "9" return byte - #char "0";
    return byte - #char "a" + 10;
}

unhex :: (s: string) -> string {
    assert(s.count % 2 == 0);
    result := alloc_string(s.count / 2);
    for i: 0..result.count - 1 result[i] = (hex_value(s[2 * i]) << 4) | hex_value(s[2 * i + 1]);
    return result;
}

hex :: (out: *String_Builder, s: string) {
    digits :: "0123456789abcdef";
    append(out, #char "[");
    for byte: s {
        append(out, digits[byte >> 4]);
        append(out, digits[byte & 15]);
    }
    append(out, #char "]");
}

owned_hex :: (out: *String_Builder, s: string) {
    hex(out, s);
    free(s);
}

separator :: (cp: int) -> bool {
    return cp == #char "a" || cp == 0 || cp == 0xFFFD;
}

snapshot :: (s: string, needle: string, n: int) {
    out: String_Builder;
    defer free_buffers(*out);
    cp, size, valid := decode_utf8(s);
    rcp, rsize, rvalid := decode_last_utf8(s);
    end, error := validate_utf8(s);
    print_to_builder(*out, "%,%,%,%,%,%,%,%|", cp, size, valid, rcp, rsize, rvalid, end, error);
    clean := to_str_lossy(s);
    defer free(clean);
    escaped := escape_bytes(s);
    defer free(escaped);
    hex(*out, clean);
    hex(*out, escaped);
    owned_hex(*out, unescape_bytes(escaped));
    owned_hex(*out, unescape_bytes(clean));
    ch, width := decode_utf8_lossy(needle);
    scalar := ifx width == 0 then 0 else ch;
    print_to_builder(*out, "%,%|", find_char(s, scalar), rfind_char(s, scalar));
    hex(*out, trim(s));
    hex(*out, trim_start(s));
    hex(*out, trim_end(s));
    owned_hex(*out, to_ascii_lowercase(s));
    owned_hex(*out, to_ascii_uppercase(s));
    rev := copy_string(s);
    reverse_chars(rev);
    owned_hex(*out, rev);
    append(*out, "|");
    for part: char_indices(s) print_to_builder(*out, "%,%,%;", part.start, part.end, part.codepoint);
    append(*out, "|");
    for chunk: utf8_chunks(s) {
        hex(*out, chunk.valid);
        hex(*out, chunk.invalid);
    }
    append(*out, "|");
    for field: fields(s) hex(*out, field);
    append(*out, "|");
    for line: lines(s) hex(*out, line);
    append(*out, "|");
    for line: lines_by_byte(s) hex(*out, line);
    append(*out, "|");
    for line: lines_with_terminator(s) hex(*out, line);
    print_to_builder(*out, "|%,%,%,%,%,%|", find(s, needle), rfind(s, needle),
                     find_byteset(s, needle), rfind_byteset(s, needle),
                     find_not_byteset(s, needle), rfind_not_byteset(s, needle));
    for at: find_iter(s, needle) print_to_builder(*out, "%,", at);
    append(*out, "|");
    for at: rfind_iter(s, needle) print_to_builder(*out, "%,", at);
    append(*out, "|");
    for piece: split_str(s, needle) hex(*out, piece);
    append(*out, "|");
    for piece: rsplit_str(s, needle) hex(*out, piece);
    append(*out, "|");
    for piece: splitn_str(s, needle, n) hex(*out, piece);
    append(*out, "|");
    for piece: rsplitn_str(s, needle, n) hex(*out, piece);
    append(*out, "|");
    owned_hex(*out, replace(s, needle, "\xFF!"));
    owned_hex(*out, replacen(s, needle, "\xFF!", n));
    print_to_builder(*out, "|%,%,%,%,%,%|", equal(s, needle), contains_str(s, needle),
                     starts_with_str(s, needle), ends_with_str(s, needle), is_ascii(s), find_non_ascii_byte(s));
    for back: bool.[false, true] {
        a, b, found := split_once_str(s, needle);
        if back a, b, found = rsplit_once_str(s, needle);
        if found {
            hex(*out, a);
            hex(*out, b);
        } else assert(a.count == 0 && b.count == 0);
        append(*out, "|");
    }
    reverse := copy_string(s);
    reverse_bytes(reverse);
    owned_hex(*out, reverse);
    owned_hex(*out, repeatn(s, n));
    hex(*out, trim_with(s, separator));
    for field: fields_with(s, separator) hex(*out, field);
    append(*out, "|");
    buffer: String_Builder;
    defer free_buffers(*buffer);
    append(*buffer, "prefix:");
    replace_into(s, needle, "\xFF!", *buffer);
    replacen_into(s, needle, "\xFF!", n, *buffer);
    to_str_lossy_into(s, *buffer);
    owned_hex(*out, builder_to_string(*buffer));
    append(*out, "\n");
    write_builder(*out);
}

main :: () {
    args := get_command_line_arguments();
    defer array_free(args);
    assert(args.count == 2);
    data, ok := File.read_entire_file(args[1]);
    assert(ok);
    defer free(data);
    for line: lines(data) {
        h, rest, has_h := split_once_str(line, "|");
        p, limit, has_p := split_once_str(rest, "|");
        assert(has_h && has_p && limit.count == 1);
        s := unhex(h);
        defer free(s);
        needle := unhex(p);
        defer free(needle);
        snapshot(s, needle, limit[0] - #char "0");
        reset_temporary_storage();
    }
}
