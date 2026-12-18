//! Run actual bstr APIs under the same KLV reader and timer as upstream memchr.
use std::io::Write;

use bstr::{ByteSlice, Finder};
use shared::Benchmark;

fn count_bytes<const N: usize, const BACK: bool>(mut s: &[u8], set: [u8; N]) -> usize {
    let mut count = 0;
    loop {
        let hit = match (N, BACK) {
            (1, false) => s.find_byte(set[0]),
            (1, true) => s.rfind_byte(set[0]),
            (_, false) => s.find_byteset(set),
            (_, true) => s.rfind_byteset(set),
        };
        let Some(at) = hit else { break };
        count += 1;
        s = if BACK { &s[..at] } else { &s[at + 1..] };
    }
    count
}

fn main() -> anyhow::Result<()> {
    let mode = std::env::args().nth(1).expect("missing mode");
    let b = Benchmark::from_stdin()?;
    let h = &b.haystack;
    let samples = match (mode.as_str(), b.model.as_str()) {
        ("memmem-oneshot", "count") => {
            let n = b.one_needle()?;
            anyhow::ensure!(!n.is_empty(), "empty count pattern");
            shared::run(&b, || Ok(shared::count_memmem(h, n, |s, n| s.find(n))))?
        }
        ("memmem-prebuilt", "count") => {
            let n = b.one_needle()?;
            anyhow::ensure!(!n.is_empty(), "empty count pattern");
            let f = Finder::new(n);
            shared::run(&b, || Ok(shared::count_memmem(h, n, |s, _| f.find(s))))?
        }
        ("memmem-prebuilt", "needles-in-needles" | "needles-in-haystack") => {
            let fs: Vec<_> = b.needles.iter().map(Finder::new).collect();
            if b.model == "needles-in-needles" {
                shared::run(&b, || {
                    let mut count = 0;
                    for (i, f) in fs.iter().enumerate() {
                        for s in &b.needles[i..] {
                            count += usize::from(f.find(s).is_some());
                        }
                    }
                    Ok(count)
                })?
            } else {
                shared::run(&b, || Ok(fs.iter().filter(|f| f.find(h).is_some()).count()))?
            }
        }
        ("memchr-oneshot" | "memrchr", "count-bytes") => {
            let x = b.one_needle_byte()?;
            if mode == "memrchr" {
                shared::run(&b, || Ok(count_bytes::<1, true>(h, [x])))?
            } else {
                shared::run(&b, || Ok(count_bytes::<1, false>(h, [x])))?
            }
        }
        ("memchr2" | "memrchr2", "count-bytes") => {
            let (x, y) = b.two_needle_bytes()?;
            if mode == "memrchr2" {
                shared::run(&b, || Ok(count_bytes::<2, true>(h, [x, y])))?
            } else {
                shared::run(&b, || Ok(count_bytes::<2, false>(h, [x, y])))?
            }
        }
        ("memchr3" | "memrchr3", "count-bytes") => {
            let (x, y, z) = b.three_needle_bytes()?;
            if mode == "memrchr3" {
                shared::run(&b, || Ok(count_bytes::<3, true>(h, [x, y, z])))?
            } else {
                shared::run(&b, || Ok(count_bytes::<3, false>(h, [x, y, z])))?
            }
        }
        _ => anyhow::bail!("unexpected engine {mode} or model {}", b.model),
    };
    let mut out = std::io::BufWriter::new(std::io::stdout().lock());
    for sample in samples {
        writeln!(out, "{},{}", sample.duration.as_nanos(), sample.count)?;
    }
    Ok(())
}
