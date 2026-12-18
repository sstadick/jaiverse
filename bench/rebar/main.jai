// memchr/rebar's KLV protocol. One full count or multi-needle query per sample.
#load "../common.jai";
Bstr :: #import "bstr";

Benchmark :: struct {
    model, haystack: string;
    needles: [..] string;
    patterns: [..] Finder;
    max_iters, max_warmup_iters, max_time, max_warmup_time: int;
}

Sample :: struct {
    ns, count: int;
}

read_input :: () -> string {
    builder: String_Builder;
    defer free_buffers(*builder);
    buf: [16384] u8 = ---;
    while true {
        n := P.read(0, buf.data, buf.count);
        assert(n >= 0);
        if n == 0 break;
        append(*builder, buf.data, n);
    }
    return builder_to_string(*builder);
}

take_key :: (rest: *string) -> string {
    colon := find_byte(rest.*, #char ":");
    assert(colon > 0);
    result := string.{ colon, rest.data };
    rest.data += colon + 1;
    rest.count -= colon + 1;
    return result;
}

parse :: (raw: string) -> Benchmark {
    rest := raw;
    b: Benchmark;
    while rest.count > 0 {
        key := take_key(*rest);
        length := number(take_key(*rest));
        assert(length < rest.count && rest[length] == 10, "invalid KLV length or terminator");
        value := string.{ length, rest.data };
        rest.data += length + 1;
        rest.count -= length + 1;
        if key == "model" b.model = value;
        else if key == "haystack" b.haystack = value;
        else if key == "pattern" array_add(*b.needles, Bstr.unescape_bytes(value));
        else if key == "max-iters" b.max_iters = number(value);
        else if key == "max-warmup-iters" b.max_warmup_iters = number(value);
        else if key == "max-time" b.max_time = number(value);
        else if key == "max-warmup-time" b.max_warmup_time = number(value);
    }
    return b;
}

count_bytes :: (b: *Benchmark, $width: int, $back: bool) -> int {
    h := b.haystack;
    x := b.needles[0][0];
    #if width >= 2 y := b.needles[1][0];
    #if width == 3 z := b.needles[2][0];

    total := 0;
    while true {
        at: int;
        #if back {
            #if width == 1 at = memrchr(x, h);
            #if width == 2 at = memrchr2(x, y, h);
            #if width == 3 at = memrchr3(x, y, z, h);
        } else {
            #if width == 1 at = memchr(x, h);
            #if width == 2 at = memchr2(x, y, h);
            #if width == 3 at = memchr3(x, y, z, h);
        }
        if at < 0 break;
        total += 1;
        #if back h.count = at;
        else {
            h.count -= at + 1;
            h.data += at + 1;
        }
    }
    return total;
}

operation :: (b: *Benchmark, $kind: string) -> int {
    #if kind == "memchr-oneshot" return count_bytes(b, 1, false);
    #if kind == "memrchr" return count_bytes(b, 1, true);
    #if kind == "memchr2" return count_bytes(b, 2, false);
    #if kind == "memrchr2" return count_bytes(b, 2, true);
    #if kind == "memchr3" return count_bytes(b, 3, false);
    #if kind == "memrchr3" return count_bytes(b, 3, true);
    #if kind == "memmem-oneshot" return count_matches(b.haystack, b.needles[0]);
    total := 0;
    #if kind == "memmem-prebuilt" {
        h := b.haystack;
        f := *b.patterns[0];
        while true {
            at := find(f, h);
            if at < 0 break;
            total += 1;
            step := at + f.needle.count;
            h.count -= step;
            h.data += step;
        }
    }
    #if kind == "needles-in-needles" {
        for *f, i: b.patterns {
            for j: i..b.needles.count - 1 if find(f, b.needles[j]) >= 0 total += 1;
        }
    }
    #if kind == "needles-in-haystack" {
        for *f: b.patterns if find(f, b.haystack) >= 0 total += 1;
    }
    return total;
}

measure :: (b: *Benchmark, verify: bool, $kind: string) {
    if verify {
        print("0,%\n", operation(b, kind));
        return;
    }
    warm := now_ns();
    for i: 1..b.max_warmup_iters {
        Testing.black_box(operation(b, kind));
        if now_ns() - warm >= b.max_warmup_time break;
    }
    samples: [..] Sample;
    defer array_free(samples);
    run_start := now_ns();
    for i: 1..b.max_iters {
        start := now_ns();
        total := operation(b, kind);
        elapsed := now_ns() - start;
        array_add(*samples, Sample.{ elapsed, total });
        if now_ns() - run_start >= b.max_time break;
    }
    out: String_Builder;
    defer free_buffers(*out);
    for sample: samples print_to_builder(*out, "%,%\n", sample.ns, sample.count);
    write_builder(*out);
}

main :: () {
    args := get_command_line_arguments();
    defer array_free(args);
    verify := args.count == 3 && args[2] == "--verify";
    assert(args.count == 2 || verify);
    mode := args[1];
    raw := read_input();
    defer free(raw);
    b := parse(raw);
    defer {
        for needle: b.needles free(needle);
        array_free(b.needles);
        array_free(b.patterns);
    }

    if mode == "memmem-prebuilt" {
        for n: b.needles array_add(*b.patterns, finder(n));
    }
    if b.model == "count" {
        assert(b.needles.count == 1 && b.needles[0].count > 0);
        if mode == "memmem-oneshot" measure(*b, verify, "memmem-oneshot");
        else {
            assert(mode == "memmem-prebuilt");
            measure(*b, verify, "memmem-prebuilt");
        }
    } else if b.model == "count-bytes" {
        for n: b.needles assert(n.count == 1);
        width := b.needles.count;
        if mode == "memchr-oneshot" && width == 1 measure(*b, verify, "memchr-oneshot");
        else if mode == "memrchr" && width == 1 measure(*b, verify, "memrchr");
        else if mode == "memchr2" && width == 2 measure(*b, verify, "memchr2");
        else if mode == "memrchr2" && width == 2 measure(*b, verify, "memrchr2");
        else if mode == "memchr3" && width == 3 measure(*b, verify, "memchr3");
        else if mode == "memrchr3" && width == 3 measure(*b, verify, "memrchr3");
        else assert(false, "expected one byte per needle and a matching engine");
    } else {
        assert(mode == "memmem-prebuilt");
        if b.model == "needles-in-needles" measure(*b, verify, "needles-in-needles");
        else {
            assert(b.model == "needles-in-haystack");
            measure(*b, verify, "needles-in-haystack");
        }
    }
}
