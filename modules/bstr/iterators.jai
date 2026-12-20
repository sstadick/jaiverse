// A lazy iterator. A `for` loop copies the current cursor. Use `next(*cursor)`
// to consume a single result and its presence flag.
Cursor :: struct(State: Type) {
    using state: State;
}

// Iterate by value, with an optional zero-based index. Use [rfind_iter] or
// [rsplit_str] to match from the right.
for_expansion :: (values: Cursor($State), body: Code, flags: For_Flags, iterators: Loop_Scope, body_scope: Loop_Scope) #expand {
    #assert flags == 0 "bstr cursors iterate by value in the selected direction";
    cursor := values;
    index := 0;
    while true {
        value, more := next(*cursor);
        if !more break;
        it := value;
        it_index := index;
        index += 1;
        #scope_bind(iterators)(it, it_index);
        #insert,scope(body_scope) body;
    }
}

// A cursor over non-overlapping match offsets.
Matches :: Cursor(Match_State);

// Non-overlapping matches, left to right. An empty needle visits every byte
// boundary, including both ends and the interior of a multi-byte character.
//
// ```jai
// hits := find_iter("abcabc", "ab");
// at, ok := next(*hits);
// assert(ok && at == 0);
// for rest: hits assert(rest == 3);
// ```
find_iter :: inline (s: string, needle: string) -> Matches {
    return .{ .{ s, finder(needle), 0, false, 0 } };
}

// Non-overlapping matches, right to left. The first match of `"aba"` in
// `"ababa"` in this direction starts at byte 2.
rfind_iter :: inline (s: string, needle: string) -> Matches {
    return .{ .{ s, finder_reverse(needle), s.count, true, 0 } };
}

// Consume one match. Returns the byte offset and whether a match was found.
next :: inline (c: *Matches) -> int, bool {
    if c.pos < 0 return -1, false;
    width := c.pattern.needle.count;
    at := c.pos;
    if width == 0 {
        if c.back c.pos -= 1;
        else c.pos = ifx at == c.text.count then -1 else at + 1;
        return at, true;
    }

    if width == 1 {
        if c.back return next_byte_match(c, true);
        return next_byte_match(c, false);
    }

    if c.back {
        at = rfind(*c.pattern, view(c.text, 0, c.pos));
        c.pos = at;
    } else {
        at = find(*c.pattern, view(c.text, c.pos, c.text.count));
        if at < 0 c.pos = -1;
        else {
            at += c.pos;
            c.pos = at + width;
        }
    }
    return at, at >= 0;
}

// A cursor over borrowed pieces, including empty ones.
Pieces :: Cursor(Split_State);

// Split left to right, preserving empty pieces. An empty delimiter splits
// at every byte boundary.
//
// ```jai
// expected := string.["", "a", "", "b", ""];
// for item, i: split_str("|a||b|", "|") assert(item == expected[i]);
// ```
split_str :: inline (s: string, needle: string) -> Pieces {
    return splitn_str(s, needle, UNLIMITED);
}

// Split from the right, yielding the rightmost piece first.
rsplit_str :: inline (s: string, needle: string) -> Pieces {
    return rsplitn_str(s, needle, UNLIMITED);
}

// Yield at most `n` pieces. Zero yields nothing. The final piece contains the
// unsplit remainder. A negative limit is an error.
splitn_str :: inline (s: string, needle: string, n: int) -> Pieces {
    assert(n >= 0);
    return .{ .{ find_iter(s, needle), 0, n } };
}

// Split at most `n` pieces from the right. Zero yields nothing.
rsplitn_str :: inline (s: string, needle: string, n: int) -> Pieces {
    assert(n >= 0);
    return .{ .{ rfind_iter(s, needle), s.count, n } };
}

// Consume one borrowed piece. A present piece may be empty.
next :: inline (c: *Pieces) -> string, bool {
    if c.left <= 0 return "", false;
    c.left -= 1;
    s := c.matches.text;
    back := c.matches.back;
    prev := c.edge;
    if c.left > 0 {
        at, found := next(*c.matches);
        if found {
            after := at + c.matches.pattern.needle.count;
            c.edge = ifx back then at else after;
            if back return view(s, after, prev), true;
            return view(s, prev, at), true;
        }
    }
    c.left = 0;
    if back return view(s, 0, prev), true;
    return view(s, prev, s.count), true;
}

// Split at the first delimiter. Returns two borrowed pieces and a success flag.
// Both pieces are empty if no delimiter occurs.
//
// ```jai
// key, val, ok := split_once_str("a=b=c", "=");
// assert(ok && key == "a" && val == "b=c");
// ```
split_once_str :: (s: string, needle: string) -> string, string, bool {
    return split_at_match(s, find(s, needle), needle.count);
}

// Split at the last delimiter, returning the left piece first.
rsplit_once_str :: (s: string, needle: string) -> string, string, bool {
    return split_at_match(s, rfind(s, needle), needle.count);
}

// A cursor over borrowed lines.
Lines :: Cursor(Line_State);

// Lines without LF or CRLF. A lone CR belongs to the line. The last LF
// never adds a further empty line, and empty input yields no lines.
//
// ```jai
// for line, i: lines("one\r\ntwo\n") {
//     assert(line == (ifx i == 0 then "one" else "two"));
// }
// ```
lines :: (s: string) -> Lines {
    return .{ .{ s, false, false } };
}

// Same results as [lines], using a byte-at-a-time scan for short records.
lines_by_byte :: (s: string) -> Lines {
    return .{ .{ s, true, false } };
}

// Lines with their original terminators. The last line can be unterminated.
lines_with_terminator :: (s: string) -> Lines {
    return .{ .{ s, false, true } };
}

// Consume one line.
next :: inline (c: *Lines) -> string, bool {
    s := c.rest;
    if s.count == 0 return "", false;
    lf := -1;
    if c.scalar {
        for byte, i: s {
            if byte == 10 {
                lf = i;
                break;
            }
        }
    } else lf = find_byte(s, 10);
    if lf < 0 {
        c.rest = "";
        return s, true;
    }
    c.rest = view(s, lf + 1, s.count);
    end := lf;
    if c.keep_end end += 1;
    else if end > 0 && s[end - 1] == 13 end -= 1;
    return view(s, 0, end), true;
}

#scope_module
UNLIMITED :: 0x7fff_ffff_ffff_ffff;

// Use a private alias because jacket doc has no page for the built-in Scope.
Loop_Scope :: Scope;

Match_State :: struct {
    text: string;
    pattern: Finder;
    pos: int;
    back: bool;
    pending: u64;
}

// Remember all matching lanes in one block. Splitting on a frequent
// delimiter then costs just a bit scan per additional match in the block.
// NEON can reject four vectors together before packing a pending mask.
next_byte_match :: inline (c: *Matches, $back: bool) -> int, bool {
    STEP :: ifx CPU == .ARM64 then 64 else 32;
    byte := c.pattern.needle[0];
    while c.pending == 0 {
        left := ifx back then c.pos else c.text.count - c.pos;
        if left < STEP {
            if back {
                at := rfind_byte(view(c.text, 0, c.pos), byte);
                c.pos = at;
                return at, at >= 0;
            }
            rel := find_byte(view(c.text, c.pos, c.text.count), byte);
            at := ifx rel < 0 then -1 else c.pos + rel;
            c.pos = ifx at < 0 then -1 else at + 1;
            return at, at >= 0;
        }
        if back c.pos -= STEP;
        p := c.text.data + c.pos;
        if !back c.pos += STEP;
        target := broadcast(u8x16, byte);
        m0 := eq(load(u8x16, p), target);
        m1 := eq(load(u8x16, p + 16), target);
        #if STEP == 64 {
            m2 := eq(load(u8x16, p + 32), target);
            m3 := eq(load(u8x16, p + 48), target);
            if none(m0 | m1 | m2 | m3) continue;
            c.pending = to_bits(m0) | (to_bits(m1) << 16) | (to_bits(m2) << 32) | (to_bits(m3) << 48);
        } else {
            c.pending = to_bits(m0) | (to_bits(m1) << 16);
        }
    }
    if back {
        lane := 63 - leading_zeros(c.pending);
        c.pending &= ~((cast(u64) 1) << lane);
        return c.pos + lane, true;
    }
    lane := trailing_zeros(c.pending);
    c.pending &= c.pending - 1;
    return c.pos - STEP + lane, true;
}

Split_State :: struct {
    matches: Matches;
    edge, left: int;
}

Line_State :: struct {
    rest: string;
    scalar, keep_end: bool;
}

split_at_match :: inline (s: string, at: int, width: int) -> string, string, bool {
    if at < 0 return "", "", false;
    return view(s, 0, at), view(s, at + width, s.count), true;
}
