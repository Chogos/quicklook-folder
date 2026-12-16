# Performance

Directory reads run off the main thread, two at a time. Expanded listings stay in
memory for the current preview. Icons are cached by file type, and rows reuse
views, layout constraints and formatted dates and sizes. Refresh replaces the
loaded entries.

## Run the benchmark

From the repository root, with a graphical macOS session:

```sh
./scripts/benchmark.sh /private/tmp/quicklook-folder-bench Sources
```

The script creates a temporary fixture with 1,900 files and 100 directories, runs
release-mode measurements, then removes the fixture. Additional directory
arguments measure one level of each directory. Their file and folder names aren't
printed.

## Reference measurements

Measured on Apple Silicon with macOS 26.7.3 and Swift 5.4 on 12 December 2026.
These are component timings, not Finder opening times.

| Work | Time |
| --- | ---: |
| 2,000 native icon API calls across 12 types | 447.3 ms |
| 2,000 dictionary cache lookups | 0.094 ms |
| First lookup of all 12 icon types (single sample) | 6.46 ms |
| Read and sort the 2,000-entry fixture | 150-160 ms |
| Read a four-entry source folder with a warm filesystem cache | 0.32 ms |

Repeated measurements are medians. The production icon cache uses `NSCache` with
its count limit set to 128 types. The dictionary
measurement illustrates the cost of cached lookups; it doesn't measure the full
rendering path. Results depend on filesystem caches, volume latency and machine
load. macOS controls Quick Look startup.
