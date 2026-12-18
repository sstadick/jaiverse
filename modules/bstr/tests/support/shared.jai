#import "Basic";
#import "Extensions/Testing";
#import "bstr";

check_owned :: (s: string, want: string) {
    defer free(s);
    expect_equal(s, want);
}

check_parts :: (values: Cursor($T), want: [] string) {
    count := 0;
    for part, i: values {
        assert(i == count && i < want.count);
        expect_equal(part, want[i]);
        count += 1;
    }
    expect_equal(count, want.count);
}
