#import "Basic";
#import "Extensions/Testing";
#import "bstr";
#import,file "support/shared.jai";

matches_are_nonoverlapping :: () {
    check_offsets(find_iter("ababa", "aba"), .[0]);
    check_offsets(rfind_iter("ababa", "aba"), .[2]);
    check_offsets(find_iter("aaaaa", "aa"), .[0, 2]);
    check_offsets(rfind_iter("aaaaa", "aa"), .[3, 1]);
    check_offsets(find_iter("é", ""), .[0, 1, 2]);
    check_offsets(rfind_iter("é", ""), .[2, 1, 0]);
    check_offsets(find_iter("", ""), .[0]);
    check_offsets(rfind_iter("", "a"), .[]);
} @test

borrowed_splits_and_limits :: () {
    check_parts(split_str("|a||b|", "|"), .["", "a", "", "b", ""]);
    check_parts(rsplit_str("ababa", "aba"), .["", "ab"]);
    check_parts(split_str("é", ""), .["", "\xC3", "\xA9", ""]);
    check_parts(rsplit_str("é", ""), .["", "\xA9", "\xC3", ""]);
    check_parts(split_str("", ""), .["", ""]);
    check_parts(split_str("", "1"), .[""]);
    check_parts(splitn_str("a:b:c", ":", 2), .["a", "b:c"]);
    check_parts(rsplitn_str("a:b:c", ":", 2), .["c", "a:b"]);
    check_parts(splitn_str("a:b", ":", 0), .[]);
    check_parts(rsplitn_str("a:b", ":", 0), .[]);
    check_parts(splitn_str("a:b", ":", 1), .["a:b"]);
    check_parts(rsplitn_str("ab", "", 3), .["", "b", "a"]);
    s := copy_string("a=b=c");
    defer free(s);
    left, right, ok := split_once_str(s, "=");
    expect(ok && left == "a" && right == "b=c");
    expect(left.data == s.data && right.data == s.data + 2);
    left, right, ok = rsplit_once_str(s, "=");
    expect(ok && left == "a=b" && right == "c");
    left, right, ok = split_once_str(s, "!");
    expect(!ok && left == "" && right == "");
    left, right, ok = rsplit_once_str(s, "");
    expect(ok && left == s && right == "");
    left, right, ok = split_once_str(s, "");
    expect(ok && left == "" && right == s);
} @test

cursor_copy_continue_and_break :: () {
    parts := split_str("a:b:c:d", ":");
    first, ok := next(*parts);
    expect(ok && first == "a");
    visits := 0;
    for part, i: parts {
        visits += 1;
        if i == 0 continue;
        expect(i == 1 && part == "c");
        break;
    }
    expect_equal(visits, 2);
    check_parts(parts, .["b", "c", "d"]);
    visited := 0;
    for line: lines("a:b\nc:d") {
        for value: split_str(line, ":") {
            visited += value.count;
        }
    }
    expect_equal(visited, 4);
} @test

line_endings :: () {
    input := "a\r\n\nb\rc\nlast\r";
    check_parts(lines(input), .["a", "", "b\rc", "last\r"]);
    check_parts(lines_by_byte(input), .["a", "", "b\rc", "last\r"]);
    check_parts(lines_with_terminator(input), .["a\r\n", "\n", "b\rc\n", "last\r"]);
    check_parts(lines(""), .[]);
    check_parts(lines_by_byte(""), .[]);
    check_parts(lines_with_terminator(""), .[]);
    check_parts(lines("\n"), .[""]);
    check_parts(lines("\r\r\n\r\n"), .["\r", ""]);
    check_parts(lines("\xFF\0\nx"), .["\xFF\0", "x"]);
} @test

owned_replacement_and_repetition :: () {
    check_owned(replace("ababa", "aba", "X"), "Xba");
    check_owned(replace("a\0b", "\0", "\xFF"), "a\xFFb");
    check_owned(replace("é", "", "-"), "-\xC3-\xA9-");
    check_owned(replace("", "", "X"), "X");
    check_owned(replace("abc", "b", ""), "ac");
    check_owned(replacen("aaa", "a", "bb", 2), "bbbba");
    check_owned(replacen("abc", "", "-", 2), "-a-bc");
    check_owned(replacen("abc", "", "-", 0), "abc");
    check_owned(repeatn("a\xFF", 3), "a\xFFa\xFFa\xFF");
    check_owned(repeatn("a", 0), "");
    check_owned(repeatn("", 0x7fff_ffff_ffff_ffff), "");
    original := "abc";
    copy := replace(original, "x", "y");
    defer free(copy);
    expect(copy.data != original.data && copy == original);
    big := repeatn("a", 8193);
    defer free(big);
    doubled := repeatn("xy", big.count);
    defer free(doubled);
    check_owned(replace(big, "a", "xy"), doubled);
    check_owned(replace(big, "a", ""), "");
    check_owned(replacen(big, "a", "", 8192), "a");
} @test

replacement_boundaries_and_growth :: () {
    // Compare the owned fast paths with the streaming API for every short
    // copy length, empty pieces, partial blocks, and longer replacements.
    input := repeatn("||a|bb|ccc|dddd|12345|123456|1234567|12345678|123456789abcdefg|123456789abcdefgh|", 4);
    defer free(input);
    pattern := "0123456789abcdefghijklmnopqrstuvwxyz";
    for n: 0..pattern.count {
        replacement := string.{ n, pattern.data };
        for delimiter: string.["|", "||", "123", ""] {
            for limit: int.[0, 1, 3, 31, 32, 99, 1000] {
                builder: String_Builder;
                defer free_buffers(*builder);
                replacen_into(input, delimiter, replacement, limit, *builder);
                expected := builder_to_string(*builder);
                defer free(expected);
                check_owned(replacen(input, delimiter, replacement, limit), expected);
            }
        }
    }
    sample := repeatn("\xFF\xE2\x82!\0", 4097);
    defer free(sample);
    escaped := escape_bytes(sample);
    defer free(escaped);
    check_owned(unescape_bytes(escaped), sample);
    clean := repeatn("��!\0", 4097);
    defer free(clean);
    check_owned(to_str_lossy(sample), clean);
} @test

into_appends_without_clearing :: () {
    out: String_Builder;
    defer free_buffers(*out);
    append(*out, "prefix:");
    replace_into("a:a", ":", "=", *out);
    replacen_into("bab", "b", "!", 1, *out);
    to_str_lossy_into("\xFFé", *out);
    check_owned(builder_to_string(*out), "prefix:a=a!ab�é");
} @test

ascii_mutation_stays_inside_slice :: () {
    buf: [258] u8;
    buf[0] = 65;
    buf[257] = 122;
    s := string.{ 256, buf.data + 1 };
    for i: 0..255 s[i] = cast(u8) i;
    make_ascii_lowercase(s);
    for i: 0..255 expect_equal(s[i], ifx i >= 65 && i <= 90 then i + 32 else i);
    make_ascii_uppercase(s);
    for i: 0..255 expect_equal(s[i], ifx i >= 97 && i <= 122 then i - 32 else i);
    reverse_bytes(s);
    expect(s[0] == 255 && s[255] == 0);
    expect(buf[0] == 65 && buf[257] == 122);
    expect_equal(find_non_ascii_byte("a\0\x7F\x80"), 3);
    check_owned(to_ascii_lowercase("AZ[É\xFF"), "az[É\xFF");
    check_owned(to_ascii_uppercase("az{é\xFF"), "AZ{é\xFF");
} @test

escape_and_unescape :: () {
    check_owned(escape_bytes(" é\xFF\0\t\r\n\\\"\x7F"), "\\x20é\\xFF\\0\\t\\r\\n\\\\\"\\x7F");
    check_owned(unescape_bytes("\\0\\n\\r\\t\\\\\\x00\\x9F\\xaB"), "\0\n\r\t\\\0\x9F\xAB");
    for s: string.["", "\\", "\\x", "\\xA", "\\xZ", "\\xZZ", "\\q", "\\u{2603}", "café\xFF", "\\x\\n", "\\xA\\n"] {
        check_owned(unescape_bytes(s), s);
    }
    check_owned(unescape_bytes("\\xZ\\n"), "\\xZ\n");
    check_owned(unescape_bytes("\\xé\\n"), "\\xé\n");
    buf: [256] u8;
    for i: 0..255 buf[i] = cast(u8) i;
    bytes := string.{ buf.count, buf.data };
    escaped := escape_bytes(bytes);
    defer free(escaped);
    expect(is_utf8(escaped));
    check_owned(unescape_bytes(escaped), bytes);
} @test

#scope_file
check_offsets :: (values: Matches, want: [] int) {
    count := 0;
    for at, i: values {
        assert(i == count && i < want.count);
        expect_equal(at, want[i]);
        count += 1;
    }
    expect_equal(count, want.count);
}
