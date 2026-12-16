#!/usr/bin/env bash
# Release-mode metadata and native icon timings; needs a graphical macOS login.
set -Eeuo pipefail

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BUILD_DIR="${QUICKLOOK_FOLDER_BENCHMARK_BUILD_DIR:-$PROJECT_ROOT/build/benchmarks}"

main() {
    case "${1:-}" in
        -h|--help)
            printf '%s\n' 'Usage: ./scripts/benchmark.sh scratch-directory [additional-directory ...]' \
                'Compile optimized Swift benchmarks, generate a temporary fixture, and print timings.' \
                'Folder names and file names are never printed. Requires a graphical macOS login.'
            return
            ;;
        '') printf '%s\n' 'A scratch directory is required; use --help for usage.' >&2; exit 1 ;;
        -*) printf 'Unknown option: %s\n' "$1" >&2; exit 1 ;;
    esac
    [[ $(uname -s) == Darwin ]] || { printf '%s\n' 'macOS is required.' >&2; exit 1; }
    command -v xcrun >/dev/null || { printf '%s\n' 'Apple Command Line Tools are required.' >&2; exit 1; }
    mkdir -p "$BUILD_DIR/.module-cache"
    xcrun --sdk macosx swiftc -O -swift-version 5 -parse-as-library \
        -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
        -module-cache-path "$BUILD_DIR/.module-cache" -framework AppKit \
        "$PROJECT_ROOT/Sources/Shared/FolderListing.swift" \
        "$PROJECT_ROOT/Tests/PerformanceBenchmarks.swift" \
        -o "$BUILD_DIR/PerformanceBenchmarks"
    "$BUILD_DIR/PerformanceBenchmarks" "$@"
}

main "$@"
