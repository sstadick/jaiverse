use bstr::ByteSlice;
use std::{env, fs, hint::black_box, time::Instant};

fn measure<F: Fn(&[u8], &[u8]) -> usize>(s: &[u8], n: &[u8], iters: usize, op: F) {
    for pass in 0..2 {
        let mut checksum = 0usize;
        let start = Instant::now();
        for _ in 0..iters {
            let value = op(black_box(s), black_box(n));
            checksum += value.wrapping_add(1);
        }
        let ns = start.elapsed().as_nanos();
        if pass == 1 {
            println!("{ns} {checksum}");
        } else {
            black_box(checksum);
        }
    }
}

fn main() {
    let args: Vec<_> = env::args().collect();
    let s = fs::read(&args[1]).unwrap();
    let n = fs::read(&args[2]).unwrap();
    let iters = args[4].parse().unwrap();
    match args[3].as_str() {
        "non-ascii" => measure(&s, &n, iters, |s, _| {
            s.find_non_ascii_byte().unwrap_or(usize::MAX)
        }),
        "valid" => measure(&s, &n, iters, |s, _| usize::from(s.is_utf8())),
        "chars" => measure(&s, &n, iters, |s, _| s.chars().map(|c| c as usize).sum()),
        "fields" => measure(&s, &n, iters, |s, _| s.fields().map(|v| v.len() + 3).sum()),
        "lines" => measure(&s, &n, iters, |s, _| s.lines().map(|v| v.len() + 3).sum()),
        "split" => measure(&s, &n, iters, |s, n| {
            s.split_str(n).map(|v| v.len() + 3).sum()
        }),
        "lower" => measure(&s, &n, iters, |s, _| {
            black_box(ByteSlice::to_ascii_lowercase(s)).len()
        }),
        "replace" => measure(&s, &n, iters, |s, n| black_box(s.replace(n, b" = ")).len()),
        "lossy" => measure(&s, &n, iters, |s, _| {
            black_box(s.to_str_lossy().into_owned()).len()
        }),
        "escape" => measure(&s, &n, iters, |s, _| {
            black_box(s.escape_bytes().to_string()).len()
        }),
        _ => panic!("unknown mode"),
    }
}
