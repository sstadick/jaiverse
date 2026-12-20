# bstr for Jai

A Jai `string` is a pointer and a byte count. This module accepts any such byte
sequence, including NULs, partial code points and invalid UTF-8. It depends
only on the standard modules shipped with Jacket 0.47.0.

```jai
#import "Basic";
#import "bstr";

main :: () {
    error := finder("ERROR");
    for line: lines("ok\r\nERROR=\xFF\n") {
        if find(error, line) < 0 continue;
        _, value, found := split_once_str(line, "=");
        if !found continue;
        text := to_str_lossy(value);
        defer free(text);
        print("%\n", text);
    }
}
```

## Choosing an operation

| Task | API |
| --- | --- |
| Search | `find`, `rfind`, `contains_str`, `starts_with_str`, `ends_with_str`, `equal` |
| Reuse a pattern | `f := finder(needle)`, `find(f, input)` or `find(*f, input)`. Use `finder_reverse` with `rfind` |
| Find one byte or a set | `find_byte`, `find_byteset`, `find_not_byteset`, and their `rfind` variants |
| Search with the byte first | `memchr`, `memchr2`, `memchr3` and their `memrchr` variants |
| Match a Unicode scalar | `find_char` and `rfind_char` match its literal UTF-8 encoding |
| Visit matches and pieces | `find_iter`, `split_str`, `splitn_str`, `split_once_str` and their reverse variants |
| Read records | `lines`, `lines_by_byte` and `lines_with_terminator` |
| Trim and split words | `trim`, `trim_start`, `trim_end`, `fields` and their `_with` predicate variants |
| Decode | `decode_utf8`, `decode_last_utf8`, their `_lossy` variants, `chars`, `char_indices` and `utf8_chunks` |
| Check and convert | `validate_utf8`, `is_utf8`, `to_str_lossy`, `is_ascii`, `find_non_ascii_byte` |
| Transform bytes | `replace`, `replacen`, `repeatn`, `escape_bytes`, `unescape_bytes`, `reverse_bytes`, `reverse_chars` |
| Change ASCII case | `to_ascii_lowercase`, `to_ascii_uppercase`, `make_ascii_lowercase`, `make_ascii_uppercase` |

## Ownership and iteration

- Finders, cursors, split pieces, lines, fields, trimmed strings and UTF-8
  chunks borrow their input. Keep the backing storage alive and unchanged.
  The finder also borrows its needle.
- `for piece, i: split_str(s, sep)` iterates a copy of a cursor with a zero-based
  index. For manual consumption, use `part, present := next(*cursor)`. A present
  result can be empty.
- Free the result of `replace`, `replacen`, `repeatn`, `to_ascii_lowercase`,
  `to_ascii_uppercase`, `to_str_lossy`, `escape_bytes` and `unescape_bytes`
  with `free`. This applies even when the contents remain unchanged.
- `replace_into`, `replacen_into` and `to_str_lossy_into` append to a
  `*String_Builder` passed last. Keep input buffers separate from the builder.
- `reverse_bytes`, `reverse_chars` and `make_ascii_*` require writable memory.
  Use `copy_string` before mutating a literal.

## Edge cases

Search offsets are byte offsets and a miss returns `-1`. Matches consumed by
an iterator, split or replacement never overlap. An empty pattern matches
every byte boundary, including both ends and positions inside UTF-8 sequences.
`splitn_str` limits the number of pieces. `replacen` limits the number of
replacements. Both take nonnegative limits.

Lines end at LF or CRLF. A lone CR is data. A final LF adds no extra line.
Fields omit empty pieces and use Unicode whitespace. A custom
`Predicate` takes a scalar as an `int` and returns `bool`.

`validate_utf8` returns the length of the valid prefix and the error length.
Zero means success, `-1` means an incomplete final sequence, and a positive
length counts malformed bytes. Lossy decoding produces one U+FFFD for each
maximal malformed subpart. `char_indices` preserves byte ranges with an
exclusive end. `reverse_chars` reverses scalars and keeps the bytes of each
malformed subpart together. Grapheme segmentation and Unicode case mapping
are outside the scope of the two sibling ports.

## Search and validation

Byte and substring search use bounded SIMD loads. ARM64 builds use NEON
automatically. Long x86-64 scans can dispatch to AVX2 at runtime. The portable
path uses 16-byte vectors. No extra compiler flags or intrinsics are needed.

On ARM64, byte searches can reject 64 bytes with a single vector reduction.
For sets larger than four bytes, two NEON registers hold a bitmap of all
256 possible byte values. Table lookups test 16 bytes at a time, including
for reverse searches and searches for nonmembers.

Substring matching checks likely positions using pairs of bytes, verifies
the full needle and falls back to Jacket's Two-Way search for dense false
positives. Long needles can skip windows containing a byte absent from the
pattern.

UTF-8 validation skips ASCII runs and checks continuation bytes in vectors.
The NEON path uses the three preceding bytes of each lane to detect missing
and unexpected continuations. The scalar decoder handles the first suspect
block so error offsets and lengths stay exact across block boundaries.

See [NOTICE](NOTICE) and [LICENSE](LICENSE) for provenance and redistribution.
