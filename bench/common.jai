#import "Basic";
P :: #import "POSIX";
Testing :: #import "Extensions/Testing";

#if #exists(STOCK) {
    #load "stock.jai";
} else {
    #import "bstr";
}

now_ns :: inline () -> int {
    stamp: P.timespec;
    status := P.clock_gettime(.MONOTONIC, *stamp);
    assert(status == 0);
    return stamp.tv_sec * 1_000_000_000 + stamp.tv_nsec;
}

number :: (s: string) -> int {
    assert(s.count > 0);
    value := 0;
    for byte: s {
        assert(byte >= #char "0" && byte <= #char "9");
        digit := cast(int) byte - #char "0";
        assert(value <= (0x7fff_ffff_ffff_ffff - digit) / 10);
        value = 10 * value + digit;
    }
    return value;
}

// The count models repeatedly search the unconsumed suffix, including
// a final empty one after a match at the end of the input.
count_matches :: (text: string, needle: string) -> int {
    s := text;
    count := 0;
    while true {
        at := find(s, needle);
        if at < 0 break;
        count += 1;
        if at == s.count break;
        step := at + max(1, needle.count);
        s.count -= step;
        s.data += step;
    }
    return count;
}
