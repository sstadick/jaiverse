# bstr measurements on 2026-12-18

AMD Ryzen 9 3950X 16-Core Processor, logical CPU 4, Linux-6.8.0-151-generic-x86_64-with-glibc2.39.

The overall table gives the median of paired Jai time divided by the named engine’s time. Smaller is better for Jai. A value of 0.80× means 20% less time. The faster sibling is the lower time of Goose and Mojo on each workload. Rebar uses the median of each engine’s round medians. Direct uses the median of calibrated batches.

Jacket covers 212 of the 267 main direct workloads. It has no inverted byte-set or transformation entry in this comparison. Boundary cases are reported separately. Very short timings are sensitive to harness overhead and clock resolution.

## Overall

| Group | Cases | Goose | Mojo | Rust bstr | Rust memchr | Jacket | Faster sibling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Rebar | 189 | 0.94× | 0.67× | 0.84× | 0.83× | 0.65× | 0.99× |
| Main direct | 267 | 0.80× | 0.58× | 0.35× | — | 0.29× | 0.84× |
| Boundary | 804 | 0.83× | 0.52× | 0.32× | — | 0.31× | 0.86× |
| substring | 186 | 0.78× | 0.46× | 0.17× | — | 0.29× | 0.84× |
| byteset | 52 | 0.97× | 0.84× | 0.90× | — | 0.70× | 1.00× |
| operations | 29 | 0.65× | 0.30× | 0.52× | — | — | 0.65× |

## Spread across workloads

Cases within the thresholds include every faster result. Each case has equal weight.

| Group | Reference | Cases | Geometric mean | Faster or tied | ≤1.10× | ≤1.25× |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Rebar | Goose | 189 | 0.85× | 166 | 183 | 185 |
| Rebar | Mojo | 189 | 0.66× | 172 | 180 | 187 |
| Rebar | Rust bstr | 189 | 0.67× | 165 | 182 | 188 |
| Rebar | Rust memchr | 189 | 0.71× | 166 | 182 | 187 |
| Rebar | Jacket | 189 | 0.41× | 175 | 179 | 185 |
| Rebar | Faster sibling | 189 | 0.91× | 151 | 175 | 183 |
| Main direct | Goose | 267 | 0.44× | 219 | 236 | 244 |
| Main direct | Mojo | 267 | 0.37× | 248 | 256 | 260 |
| Main direct | Rust bstr | 267 | 0.17× | 248 | 251 | 261 |
| Main direct | Jacket | 212 | 0.17× | 182 | 206 | 210 |
| Main direct | Faster sibling | 267 | 0.60× | 212 | 230 | 239 |
| Boundary | Goose | 804 | 0.71× | 596 | 679 | 754 |
| Boundary | Mojo | 804 | 0.47× | 777 | 791 | 793 |
| Boundary | Rust bstr | 804 | 0.23× | 765 | 783 | 791 |
| Boundary | Jacket | 804 | 0.31× | 671 | 710 | 762 |
| Boundary | Faster sibling | 804 | 0.76× | 585 | 670 | 746 |

## Rebar repeatability

Spread compares the slowest round median with the fastest for each workload across 3 rounds. The count includes workloads where the difference was at most 5% of the fastest time.

| Engine | Median spread | Within 5% |
| --- | ---: | ---: |
| Jai | 0.46% | 150 / 189 |
| Goose | 0.42% | 155 / 189 |
| Mojo | 0.57% | 169 / 189 |
| Rust bstr | 0.50% | 154 / 189 |
| Rust memchr | 0.54% | 160 / 189 |
| Jacket | 0.59% | 164 / 189 |

## Stock Jacket byte search

This table uses Jacket time as the numerator, so a value above 1.00× means Jacket took longer.

| Group | Cases | Jacket / Jai | Jacket / Goose | Jacket / Mojo | Jacket / Rust bstr |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rebar | 189 | 1.54× | 1.50× | 1.20× | 1.22× |
| Rebar bytes and small sets | 78 | 1.25× | 1.25× | 1.00× | 1.04× |
| Rebar memchr/oneshot | 15 | 1.20× | 1.29× | 1.00× | 1.23× |
| Rebar memchr2 | 12 | 1.35× | 1.32× | 0.93× | 1.06× |
| Rebar memchr3 | 12 | 1.23× | 1.20× | 1.00× | 1.15× |
| Rebar memrchr | 15 | 1.29× | 1.25× | 1.00× | 1.04× |
| Rebar memrchr2 | 12 | 1.14× | 1.15× | 0.93× | 1.00× |
| Rebar memrchr3 | 12 | 1.18× | 1.08× | 1.00× | 1.00× |
| Rebar one-shot substrings | 54 | 3.61× | 3.00× | 2.09× | 1.65× |
| Rebar prepared substrings | 57 | 1.91× | 1.58× | 1.08× | 1.46× |
| Direct substrings | 186 | 3.49× | 1.81× | 1.44× | 0.73× |
| Direct byte sets | 26 | 1.44× | 1.53× | 1.11× | 1.02× |
| Main direct | 212 | 3.47× | 1.80× | 1.31× | 0.89× |
| Boundary | 804 | 3.25× | 1.89× | 1.24× | 0.89× |

## Scanning 1 MiB for absent bytes

Median microseconds to scan the entire input once through the byte-set API. Each row searches for any of the indicated number of distinct bytes. Lower times are faster.

| Direction | Set size | Jai | Jacket | Goose | Mojo | Rust bstr |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Forward | 1 | 10.69 | 11.10 | 11.06 | 16.35 | 10.85 |
| Forward | 2 | 13.79 | 13.97 | 14.17 | 16.65 | 13.78 |
| Forward | 3 | 16.37 | 16.62 | 17.20 | 19.79 | 16.41 |
| Forward | 4 | 19.94 | 608.22 | 357.06 | 440.16 | 537.75 |
| Reverse | 1 | 10.98 | 10.89 | 11.43 | 16.01 | 11.07 |
| Reverse | 2 | 13.47 | 13.46 | 14.64 | 15.89 | 14.61 |
| Reverse | 3 | 16.88 | 16.46 | 17.80 | 16.41 | 17.78 |
| Reverse | 4 | 19.53 | 731.63 | 351.71 | 412.98 | 451.52 |

## Short records

Find the newline and the first pipe in each of 14,972 dictionary records, in memory. The [record results](records.csv) are separate from the aggregate ratios.

| Engine | µs per pass | ns per record | Time relative to Jai |
| --- | ---: | ---: | ---: |
| Jai | 141.54 | 9.45 | 1.00× |
| Jacket | 237.24 | 15.85 | 1.68× |
| Goose | 196.80 | 13.14 | 1.39× |
| Mojo | 144.71 | 9.67 | 1.02× |
| Rust bstr | 310.83 | 20.76 | 2.20× |

The following ratio tables return to Jai time as the numerator.

## Rebar

| Group | Cases | Goose | Mojo | Rust bstr | Rust memchr | Jacket | Faster sibling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| memchr/oneshot | 15 | 1.00× | 0.86× | 0.88× | 0.80× | 0.84× | 1.00× |
| memchr2 | 12 | 1.00× | 0.77× | 0.80× | 0.89× | 0.74× | 1.00× |
| memchr3 | 12 | 1.00× | 0.88× | 0.88× | 0.86× | 0.82× | 1.00× |
| memmem/oneshot | 54 | 0.83× | 0.55× | 0.57× | 0.75× | 0.28× | 0.90× |
| memmem/prebuilt | 57 | 0.86× | 0.52× | 0.86× | 0.86× | 0.52× | 0.89× |
| memrchr | 15 | 1.00× | 0.80× | 0.80× | 0.82× | 0.78× | 1.00× |
| memrchr2 | 12 | 1.00× | 0.82× | 0.86× | 0.86× | 0.89× | 1.00× |
| memrchr3 | 12 | 0.95× | 1.00× | 0.82× | 0.84× | 0.87× | 1.04× |

## Substring

| Group | Cases | Goose | Mojo | Rust bstr | Rust memchr | Jacket | Faster sibling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| count | 31 | 0.79× | 0.46× | 0.47× | — | 0.90× | 0.80× |
| find | 31 | 0.77× | 0.46× | 0.45× | — | 0.24× | 0.81× |
| prepared-find | 31 | 0.80× | 0.46× | 0.48× | — | 0.93× | 0.82× |
| prepared-rfind | 31 | 0.95× | 0.47× | 0.12× | — | 0.29× | 0.95× |
| rcount | 31 | 0.41× | 0.36× | 0.07× | — | 0.21× | 0.84× |
| rfind | 31 | 0.75× | 0.62× | 0.03× | — | 0.03× | 0.87× |

## Byteset

| Group | Cases | Goose | Mojo | Rust bstr | Rust memchr | Jacket | Faster sibling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| find-not-set | 13 | 1.05× | 1.10× | 0.93× | — | — | 1.12× |
| find-set | 13 | 0.97× | 0.83× | 0.71× | — | 0.56× | 0.97× |
| rfind-not-set | 13 | 0.82× | 0.77× | 0.98× | — | — | 0.90× |
| rfind-set | 13 | 0.95× | 0.80× | 0.90× | — | 0.76× | 1.00× |

## Operations

| Group | Cases | Goose | Mojo | Rust bstr | Rust memchr | Jacket | Faster sibling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| chars | 3 | 0.71× | 0.61× | 0.98× | — | — | 0.71× |
| escape | 3 | 0.94× | 0.51× | 0.39× | — | — | 0.94× |
| fields | 3 | 0.55× | 0.39× | 0.33× | — | — | 0.55× |
| lines | 3 | 0.92× | 0.85× | 0.70× | — | — | 0.92× |
| lossy | 3 | 0.12× | 0.09× | 0.40× | — | — | 0.12× |
| lower | 3 | 0.54× | 0.07× | 0.52× | — | — | 0.54× |
| non-ascii | 2 | 0.02× | 0.02× | 0.67× | — | — | 0.02× |
| replace | 3 | 0.65× | 0.26× | 0.34× | — | — | 0.65× |
| split | 3 | 0.66× | 0.33× | 0.40× | — | — | 0.66× |
| valid | 3 | 0.02× | 0.01× | 0.67× | — | — | 0.02× |

## Boundary

| Group | Cases | Goose | Mojo | Rust bstr | Rust memchr | Jacket | Faster sibling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| count | 134 | 0.86× | 0.50× | 0.36× | — | 0.24× | 0.88× |
| find | 134 | 0.74× | 0.47× | 0.32× | — | 0.27× | 0.79× |
| prepared-find | 134 | 0.88× | 0.65× | 0.86× | — | 0.47× | 0.89× |
| prepared-rfind | 134 | 0.89× | 0.50× | 0.25× | — | 0.55× | 0.89× |
| rcount | 134 | 0.84× | 0.47× | 0.17× | — | 0.26× | 0.86× |
| rfind | 134 | 0.71× | 0.49× | 0.14× | — | 0.28× | 0.76× |

## Where Jai took longer

Times are nanoseconds per operation. Each group includes the five largest absolute gaps against the faster sibling. Also included are all gaps above 10% when the faster sibling took at least 1 µs. This keeps ratios on very short calls from dominating the list. A Rebar operation can include many searches.

| Suite | Case | Mode | Jai | Goose | Mojo | Rust bstr | Jacket | Jai / faster sibling |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| rebar | memmem/sliceslice/short | memmem/prebuilt | 6,290,000.0 | 4,900,000.0 | 11,830,000.0 | 9,760,000.0 | 53,330,000.0 | 1.28× |
| rebar | memchr/sherlock/common/huge3 | memrchr3 | 578,920.0 | 608,300.0 | 508,560.0 | 734,320.0 | 1,050,000.0 | 1.14× |
| rebar | memchr/sherlock/common/huge2 | memrchr2 | 377,290.0 | 469,520.0 | 333,040.0 | 442,360.0 | 702,870.0 | 1.13× |
| rebar | memchr/sherlock/verycommon/huge1 | memrchr | 431,940.0 | 517,540.0 | 390,680.0 | 527,550.0 | 836,520.0 | 1.11× |
| rebar | memmem/pathological/rare-repeated-huge-match | memmem/oneshot | 93,280.0 | 1,030,000.0 | 70,020.0 | 2,170,000.0 | 3,920,000.0 | 1.33× |
| rebar | memchr/sherlock/uncommon/huge1 | memrchr | 72,610.0 | 86,530.0 | 58,900.0 | 97,360.0 | 105,930.0 | 1.23× |
| rebar | memchr/sherlock/uncommon/huge1 | memchr/oneshot | 68,930.0 | 85,230.0 | 60,260.0 | 94,340.0 | 109,870.0 | 1.14× |
| rebar | memmem/subtitles/rare/huge-en-huge-needle | memmem/prebuilt | 12,380.0 | 9,980.0 | 9,810.0 | 8,630.0 | 8,270.0 | 1.26× |
| substring | long-needle | rcount | 24,274.9 | 23,007.5 | 27,144.6 | 4,189,857.0 | 6,802,145.5 | 1.06× |
| substring | two-byte-miss | prepared-rfind | 14,016.2 | 13,322.0 | 39,009.8 | 2,843,905.3 | 46,398.7 | 1.05× |
| substring | two-byte-miss | rcount | 13,972.1 | 13,296.1 | 38,665.3 | 2,846,680.3 | 45,921.4 | 1.05× |
| byteset | large-not-three-miss | find-not-set | 13,949.7 | 13,300.1 | 16,321.4 | 426,183.4 | — | 1.05× |
| substring | two-byte-miss | rfind | 13,939.0 | 13,360.4 | 66,579.4 | 2,842,396.8 | 46,067.5 | 1.04× |
| boundary | n1026-p3-middle | prepared-rfind | 26.1 | 20.1 | 30.7 | 736.9 | 32.2 | 1.30× |
| boundary | n1056-p3-middle | prepared-rfind | 25.8 | 19.8 | 30.5 | 754.7 | 31.4 | 1.30× |
| boundary | n64-p3-middle | rcount | 21.3 | 15.3 | 47.3 | 119.6 | 99.7 | 1.39× |
| boundary | n1055-p3-middle | prepared-rfind | 26.0 | 20.0 | 30.7 | 756.9 | 32.4 | 1.30× |
| boundary | n65-p3-middle | rcount | 21.3 | 15.3 | 48.1 | 124.5 | 100.8 | 1.39× |

[Method and reproduction commands](../../README.md) · [Rebar metadata](rebar/environment.json) · [Round 1](rebar/round-1.csv) · [Round 2](rebar/round-2.csv) · [Round 3](rebar/round-3.csv) · [Direct CSV](direct.csv) · [Boundary CSV](boundary.csv)
