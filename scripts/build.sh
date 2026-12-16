#!/usr/bin/env bash
# Requires the Bash 3.2 and Apple Command Line Tools supplied with macOS.
set -Eeuo pipefail

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly BUILD_DIR="$PROJECT_ROOT/build"
readonly DIST_DIR="$PROJECT_ROOT/dist"
STAGING_DIR=""

usage() {
    cat <<'USAGE'
Usage: ./scripts/build.sh [--universal]

Build a locally ad-hoc signed QuickLook Folder.app and QuickLook-Folder.zip in
dist/ using Apple's Command Line Tools. The default builds for this Mac;
--universal builds arm64 + x86_64.
No downloads, installation, Finder restart, or extension registration occur.
USAGE
}

die() {
    printf 'QuickLook Folder build: %s\n' "$*" >&2
    exit 1
}

cleanup() {
    local exit_code=$?
    trap - EXIT
    if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
        rm -rf -- "$STAGING_DIR"
    fi
    exit "$exit_code"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

build_architecture() {
    local architecture=$1
    local sdk_path=$2
    local destination="$BUILD_DIR/$architecture"
    mkdir -p "$destination" "$BUILD_DIR/.module-cache/$architecture"

    printf 'Building %s…\n' "$architecture"
    xcrun --sdk macosx swiftc \
        -O -swift-version 5 -sdk "$sdk_path" \
        -target "$architecture-apple-macosx11.0" \
        -module-cache-path "$BUILD_DIR/.module-cache/$architecture" \
        -module-name QuickLookFolder \
        -framework AppKit -framework Quartz \
        "${SHARED_SOURCES[@]}" "$PROJECT_ROOT/Sources/App/main.swift" \
        -o "$destination/QuickLookFolder"

    # App extensions enter through the system's NSExtensionMain, rather than main.
    xcrun --sdk macosx swiftc \
        -O -swift-version 5 -sdk "$sdk_path" \
        -target "$architecture-apple-macosx11.0" \
        -module-cache-path "$BUILD_DIR/.module-cache/$architecture" \
        -module-name QuickLookFolderPreview -parse-as-library -application-extension \
        -framework AppKit -framework Quartz \
        -Xlinker -e -Xlinker _NSExtensionMain \
        "${SHARED_SOURCES[@]}" "${EXTENSION_SOURCES[@]}" \
        -o "$destination/QuickLookFolderPreview"
}

main() {
    local universal=false
    case "${1:-}" in
        '') ;;
        --universal) universal=true ;;
        -h|--help) usage; return ;;
        *) usage >&2; die "unknown argument: $1" ;;
    esac
    [[ $# -le 1 ]] || die "only one option is accepted"
    [[ $(uname -s) == Darwin ]] || die "macOS is required"
    command -v xcrun >/dev/null || die "install Apple's Command Line Tools first"
    command -v codesign >/dev/null || die "codesign is required"

    local sdk_path
    sdk_path=$(xcrun --sdk macosx --show-sdk-path)
    shopt -s nullglob
    SHARED_SOURCES=("$PROJECT_ROOT"/Sources/Shared/*.swift)
    EXTENSION_SOURCES=("$PROJECT_ROOT"/Sources/Extension/*.swift)
    [[ ${#SHARED_SOURCES[@]} -gt 0 ]] || die "Sources/Shared/*.swift sources are missing"
    [[ ${#EXTENSION_SOURCES[@]} -gt 0 ]] || die "extension sources are missing"
    [[ -f "$PROJECT_ROOT/Sources/App/main.swift" ]] || die "host source is missing"

    local architecture
    local architectures=()
    if [[ "$universal" == true ]]; then
        architectures=(arm64 x86_64)
    else
        architecture=$(uname -m)
        case "$architecture" in
            arm64|x86_64) architectures=("$architecture") ;;
            *) die "unsupported host architecture: $architecture" ;;
        esac
    fi

    mkdir -p "$BUILD_DIR" "$DIST_DIR" "$BUILD_DIR/.module-cache/icon"
    for architecture in "${architectures[@]}"; do
        build_architecture "$architecture" "$sdk_path"
    done

    # Keep signing outside cloud-synced Documents folders, whose providers may
    # attach Finder metadata while a bundle is being assembled.
    STAGING_DIR=$(mktemp -d "${TMPDIR:-/tmp}/QuickLookFolder-build.XXXXXX")
    local app_bundle="$STAGING_DIR/QuickLook Folder.app"
    local extension_bundle="$app_bundle/Contents/PlugIns/QuickLookFolderPreview.appex"
    mkdir -p "$app_bundle/Contents/MacOS" "$app_bundle/Contents/Resources" \
        "$extension_bundle/Contents/MacOS"
    cp -X "$PROJECT_ROOT/Resources/App-Info.plist" "$app_bundle/Contents/Info.plist"
    cp -X "$PROJECT_ROOT/Resources/Extension-Info.plist" "$extension_bundle/Contents/Info.plist"
    # Generate from this Mac's native system folder icon; no Apple artwork is
    # checked into or licensed as part of the open-source project.
    xcrun --sdk macosx swiftc -swift-version 5 -sdk "$sdk_path" \
        -module-cache-path "$BUILD_DIR/.module-cache/icon" \
        -framework AppKit "$PROJECT_ROOT/scripts/make-icon.swift" \
        -o "$BUILD_DIR/make-icon"
    "$BUILD_DIR/make-icon" "$BUILD_DIR/QuickLookFolder.icns"
    cp -X "$BUILD_DIR/QuickLookFolder.icns" "$app_bundle/Contents/Resources/"
    printf 'APPL????' > "$app_bundle/Contents/PkgInfo"
    printf 'XPC!????' > "$extension_bundle/Contents/PkgInfo"

    if [[ "$universal" == true ]]; then
        xcrun lipo -create "$BUILD_DIR/arm64/QuickLookFolder" "$BUILD_DIR/x86_64/QuickLookFolder" \
            -output "$app_bundle/Contents/MacOS/QuickLookFolder"
        xcrun lipo -create "$BUILD_DIR/arm64/QuickLookFolderPreview" "$BUILD_DIR/x86_64/QuickLookFolderPreview" \
            -output "$extension_bundle/Contents/MacOS/QuickLookFolderPreview"
    else
        cp -X "$BUILD_DIR/${architectures[0]}/QuickLookFolder" "$app_bundle/Contents/MacOS/"
        cp -X "$BUILD_DIR/${architectures[0]}/QuickLookFolderPreview" "$extension_bundle/Contents/MacOS/"
    fi

    plutil -lint "$app_bundle/Contents/Info.plist" "$extension_bundle/Contents/Info.plist" \
        "$PROJECT_ROOT/Resources/App.entitlements" "$PROJECT_ROOT/Resources/Extension.entitlements"
    codesign --force --sign - --entitlements "$PROJECT_ROOT/Resources/Extension.entitlements" \
        "$extension_bundle"
    codesign --force --sign - --entitlements "$PROJECT_ROOT/Resources/App.entitlements" \
        "$app_bundle"
    codesign --verify --deep --strict --verbose=2 "$app_bundle"
    xcrun lipo -info "$app_bundle/Contents/MacOS/QuickLookFolder"
    xcrun lipo -info "$extension_bundle/Contents/MacOS/QuickLookFolderPreview"
    file "$app_bundle/Contents/MacOS/QuickLookFolder" \
        "$extension_bundle/Contents/MacOS/QuickLookFolderPreview"

    # Package before entering a synced directory; do not include Finder/resource
    # fork metadata in the distributable archive.
    ditto -c -k --norsrc --noextattr --keepParent "$app_bundle" "$STAGING_DIR/QuickLook-Folder.zip"
    mv -f "$STAGING_DIR/QuickLook-Folder.zip" "$DIST_DIR/QuickLook-Folder.zip"

    # Replace only the generated build product after compilation and verification.
    rm -rf -- "$DIST_DIR/QuickLook Folder.app"
    mv "$app_bundle" "$DIST_DIR/QuickLook Folder.app"
    printf '\nBuilt: %s\n' "$DIST_DIR/QuickLook Folder.app"
    printf 'Archive: %s\n' "$DIST_DIR/QuickLook-Folder.zip"
    printf '%s\n' 'This local build is ad-hoc signed, not Apple-notarized.'
}

main "$@"
