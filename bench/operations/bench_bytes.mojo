"""Time byte operations on the same inputs as the Jai and Goose runners."""

from std.benchmark import black_box
from std.sys import argv
from std.time import perf_counter_ns

import bstr


def _operation[
    mode: Int
](
    s: Span[mut=False, UInt8, _], needle: Span[mut=False, UInt8, _]
) raises -> Int:
    var total = 0
    comptime match mode:
        case 0:
            return bstr.find_non_ascii_byte(s)
        case 1:
            return Int(bstr.is_utf8(s))
        case 2:
            for cp in bstr.chars(s):
                total += cp
        case 3:
            for field in bstr.fields(s):
                total += len(field) + 3
        case 4:
            for line in bstr.lines(s):
                total += len(line) + 3
        case 5:
            for piece in bstr.split_str(s, needle):
                total += len(piece) + 3
        case 6:
            var lower = bstr.to_ascii_lowercase(s)
            return len(black_box(Span(lower)))
        case 7:
            var replaced = bstr.replace(s, needle, " = ".as_bytes())
            return len(black_box(Span(replaced)))
        case 8:
            var text = bstr.to_str_lossy(s)
            return len(black_box(Span(text)))
        case 9:
            var escaped = bstr.escape_bytes(s)
            return len(black_box(Span(escaped)))
        case _:
            raise Error("unknown operation")
    return total


def _measure[
    mode: Int
](
    s: Span[mut=False, UInt8, _],
    needle: Span[mut=False, UInt8, _],
    iterations: Int,
) raises:
    var elapsed = 0
    var checksum = 0
    for _ in range(2):
        checksum = 0
        var start = perf_counter_ns()
        for _ in range(iterations):
            checksum += _operation[mode](black_box(s), black_box(needle)) + 1
        elapsed = perf_counter_ns() - start
        _ = black_box(checksum)
    print(t"{elapsed} {checksum}")


def main() raises:
    var args = argv()
    if len(args) != 5:
        raise Error("expected haystack needle mode iterations")
    var data = open(args[1], "r").read_bytes()
    var needle = open(args[2], "r").read_bytes()
    var iterations = Int(args[4])
    comptime names = (
        "non-ascii",
        "valid",
        "chars",
        "fields",
        "lines",
        "split",
        "lower",
        "replace",
        "lossy",
        "escape",
    )
    comptime for mode in range(len(names)):
        if args[3] == names[mode]:
            _measure[mode](Span(data), Span(needle), iterations)
            return
    raise Error("unknown operation")
