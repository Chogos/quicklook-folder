#!/usr/bin/env bash
# Model tests and optional AppKit integration tests; no package downloads.
set -Eeuo pipefail

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BUILD_DIR="$PROJECT_ROOT/build/tests"

main() {
    local include_ui=false
    [[ $# -le 1 ]] || { printf '%s\n' 'Only one test option is accepted.' >&2; exit 1; }
    case "${1:-}" in
        '') ;;
        --ui) include_ui=true ;;
        -h|--help)
            printf '%s\n' 'Usage: ./scripts/test.sh [--ui]' \
                'Compile and run the Foundation-only folder listing tests on macOS.' \
                'Use --ui to also run AppKit browser integration tests in a graphical login session.'
            return
            ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; exit 1 ;;
    esac
    [[ $(uname -s) == Darwin ]] || { printf '%s\n' 'macOS is required.' >&2; exit 1; }
    command -v xcrun >/dev/null || { printf '%s\n' 'Apple Command Line Tools are required.' >&2; exit 1; }
    mkdir -p "$BUILD_DIR" "$PROJECT_ROOT/build/.module-cache/tests"
    xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library \
        -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
        -module-cache-path "$PROJECT_ROOT/build/.module-cache/tests" \
        "$PROJECT_ROOT/Sources/Shared/FolderListing.swift" \
        "$PROJECT_ROOT/Tests/FolderListingTests.swift" \
        -o "$BUILD_DIR/FolderListingTests"
    "$BUILD_DIR/FolderListingTests"
    if [[ "$include_ui" == true ]]; then
        shopt -s nullglob
        local shared_sources=("$PROJECT_ROOT"/Sources/Shared/*.swift)
        xcrun --sdk macosx swiftc -swift-version 5 -parse-as-library \
            -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
            -module-cache-path "$PROJECT_ROOT/build/.module-cache/tests" \
            -framework AppKit \
            "${shared_sources[@]}" \
            "$PROJECT_ROOT/Tests/BrowserTests.swift" \
            -o "$BUILD_DIR/BrowserTests"
        "$BUILD_DIR/BrowserTests"
    fi
}

main "$@"
