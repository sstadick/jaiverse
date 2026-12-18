// A separator predicate receives a Unicode scalar or U+FFFD for malformed input.
Predicate :: #type (cp: int) -> bool;

// Unicode White_Space. Includes NBSP and ideographic space, excludes U+200B.
is_whitespace :: (cp: int) -> bool {
    if cp < 0x80 return cp == 32 || (cp >= 9 && cp <= 13);
    return cp == 0x85 || cp == 0xA0 || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A)
        || cp == 0x2028 || cp == 0x2029 || cp == 0x202F || cp == 0x205F || cp == 0x3000;
}

// Borrow the suffix after removing leading scalars that satisfy `predicate`.
trim_start_with :: (s: string, predicate: Predicate) -> string {
    start := 0;
    while start < s.count {
        cp, size := decode_utf8_lossy(view(s, start, s.count));
        if !predicate(cp) break;
        start += size;
    }
    return view(s, start, s.count);
}

// Borrow the prefix before trailing scalars that satisfy `predicate`.
trim_end_with :: (s: string, predicate: Predicate) -> string {
    end := s.count;
    while end > 0 {
        cp, size := decode_last_utf8_lossy(view(s, 0, end));
        if !predicate(cp) break;
        end -= size;
    }
    return view(s, 0, end);
}

// Borrow the middle after removing matching scalars from both ends.
//
// ```jai
// dash :: (cp: int) -> bool {
//     return cp == #char "-";
// }
// assert(trim_with("--first-last--", dash) == "first-last");
// ```
trim_with :: (s: string, predicate: Predicate) -> string {
    return trim_end_with(trim_start_with(s, predicate), predicate);
}

// Borrow the input without leading Unicode whitespace.
trim_start :: (s: string) -> string {
    return trim_start_with(s, is_whitespace);
}

// Borrow the input without trailing Unicode whitespace.
trim_end :: (s: string) -> string {
    return trim_end_with(s, is_whitespace);
}

// Borrow the input without surrounding Unicode whitespace.
//
// ```jai
// assert(trim("\t\xC2\xA0hello　\n") == "hello");
// ```
trim :: (s: string) -> string {
    return trim_with(s, is_whitespace);
}

// A cursor over nonempty borrowed fields.
Fields :: Cursor(Field_State);

// Split on scalars satisfying `predicate`. Runs of separators are skipped.
// Malformed subparts reach the predicate as U+FFFD but retain their original
// bytes when included in a field.
fields_with :: (s: string, predicate: Predicate) -> Fields {
    return .{ .{ s, predicate } };
}

// Split on runs of Unicode whitespace. Empty input yields no fields.
//
// ```jai
// words := fields("  alpha\tbeta  ");
// first, ok := next(*words);
// assert(ok && first == "alpha");
// ```
fields :: (s: string) -> Fields {
    return fields_with(s, is_whitespace);
}

// Consume a field. Each decoded scalar visits the predicate once.
next :: inline (c: *Fields) -> string, bool {
    s := c.rest;
    start := 0;
    i := 0;
    while i < s.count {
        size := 1;
        if s[i] < 0x80 {
            if !c.separator(s[i]) {
                i += 1;
                continue;
            }
        } else {
            cp: int;
            cp, size, _ = decode_multibyte(view(s, i, s.count));
            if !c.separator(cp) {
                i += size;
                continue;
            }
        }
        if start < i {
            c.rest = view(s, i + size, s.count);
            return view(s, start, i), true;
        }
        i += size;
        start = i;
    }
    c.rest = "";
    return view(s, start, s.count), start < s.count;
}

#scope_module
Field_State :: struct {
    rest: string;
    separator: Predicate;
}
