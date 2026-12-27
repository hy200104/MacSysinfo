#!/bin/bash
# Build MacSysinfo with the Xcode Command Line Tools only (no Xcode, no SwiftPM).
#
#   ./build.sh          build build/MacSysinfo.app
#   ./build.sh test     build everything and run the MonitorCore test runner
#
# Why this script does not just call `swift build`: on this machine the CLT
# ships two conflicting SwiftBridging module maps (usr/include/swift/module.modulemap
# and usr/include/swift/bridging.modulemap). We compile against a copy of
# usr/include with the stale map removed and pass that copy via -resource-dir.
# The copy lives under build/toolchain and is recreated on each run.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

MODE="${1:-app}"
BUILD="$ROOT/build"
CLT="/Library/Developer/CommandLineTools"
CLT_INCLUDE="$CLT/usr/include"
TARGET_ARCH="$(uname -m)"

# Where the cleaned-up clang importer headers live. Layout mirrors the CLT's
# usr/ so that -resource-dir points at <copy>/usr/lib/swift and the compiler
# picks up <copy>/usr/include instead of the CLT's conflicting one.
FIXED_USR="$BUILD/toolchain/usr"
FIXED_RESOURCE="$FIXED_USR/lib/swift"

info() { printf '==> %s\n' "$*"; }
fail() { printf 'error: %s\n' "$*" >&2; exit 1; }

# Keep all scratch state inside the project so the build never depends on, or
# pollutes, the user's home directory.
rm -rf "$BUILD"
mkdir -p "$BUILD/obj" "$BUILD/mod" "$BUILD/lib" "$BUILD/tmp" "$BUILD/module-cache" "$BUILD/toolchain/usr"

if [ ! -d "$CLT_INCLUDE" ] || [ ! -d "$CLT/usr/lib/swift" ]; then
    fail "Xcode Command Line Tools not found at $CLT. Run: xcode-select --install"
fi

SDK="$(xcrun --show-sdk-path)" || fail "xcrun could not locate the macOS SDK"
CLANG="$(xcrun -f clang)" || fail "clang not found"
SWIFTC="$(xcrun -f swiftc)" || fail "swiftc not found"

# --- Fixed Swift resource directory (header copy + symlinked compiler bits) ---
info "Preparing clang-compatible Swift resource directory"
cp -R "$CLT_INCLUDE" "$FIXED_USR/include"
# Stale duplicate of swift/bridging.modulemap defining module SwiftBridging.
rm -f "$FIXED_USR/include/swift/module.modulemap"
ln -s "$CLT/usr/lib" "$FIXED_USR/lib"
ln -s "$CLT/usr/bin" "$FIXED_USR/bin"

export TMPDIR="$BUILD/tmp"
export CLANG_MODULE_CACHE_PATH="$BUILD/module-cache"

compile() {
    # compile <log> <command...>: run quietly, print compiler errors on failure.
    local log="$1"; shift
    if ! "$@" >"$log" 2>&1; then
        printf 'error: build command failed, see %s\n' "$log" >&2
        grep -E 'error:' "$log" | head -20 >&2 || true
        exit 1
    fi
}

# --- C shim: read-only AppleSMC client --------------------------------------
info "Compiling AppleSMC client (macOS 13+)"
compile "$BUILD/smc-build.log" \
    "$CLANG" -O2 -Wall -Wextra -Werror -mmacosx-version-min=13.0 \
    -isysroot "$SDK" -I Sources/CSMC/include \
    -c Sources/CSMC/smc.c -o "$BUILD/obj/smc.o"

SWIFT_FLAGS=(
    -resource-dir "$FIXED_RESOURCE"
    -sdk "$SDK"
    -target "$TARGET_ARCH-apple-macos13.0"
    -swift-version 5
    -I Sources/CSMC/include
)

# --- MonitorCore: sensor mapping, formatting, and the SMC reader ------------
info "Building MonitorCore"
compile "$BUILD/core-build.log" \
    "$SWIFTC" "${SWIFT_FLAGS[@]}" \
    -module-name MonitorCore \
    -emit-library -static \
    -emit-module -emit-module-path "$BUILD/mod/MonitorCore.swiftmodule" \
    Sources/MonitorCore/*.swift "$BUILD/obj/smc.o" \
    -o "$BUILD/lib/libMonitorCore.a"

if [ "$MODE" = "test" ]; then
    # The runner links against the built library; the app is still built below
    # so `./build.sh test` always verifies the deliverable.
    info "Building test runner"
    compile "$BUILD/test-build.log" \
        "$SWIFTC" "${SWIFT_FLAGS[@]}" \
        -I "$BUILD/mod" -L "$BUILD/lib" -lMonitorCore \
        Tests/MonitorCoreTests/main.swift "$BUILD/obj/smc.o" \
        -o "$BUILD/MonitorCoreTests"
fi

# --- Menu bar app ------------------------------------------------------------
info "Building MacSysinfo executable"
compile "$BUILD/app-build.log" \
    "$SWIFTC" "${SWIFT_FLAGS[@]}" \
    -I "$BUILD/mod" -L "$BUILD/lib" -lMonitorCore \
    Sources/MacSysinfo/*.swift "$BUILD/obj/smc.o" \
    -o "$BUILD/MacSysinfo"

# --- Assemble and ad-hoc sign the .app bundle --------------------------------
info "Assembling MacSysinfo.app"
APP="$BUILD/MacSysinfo.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/MacSysinfo" "$APP/Contents/MacOS/MacSysinfo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Strip Finder/provenance xattrs so the ad-hoc signature verifies cleanly.
# This workspace is fileprovider-synced and the sync service can re-attach
# com.apple.FinderInfo / com.apple.fileprovider.fpfs#P to a directory within
# seconds, which makes codesign report "resource fork, Finder information, or
# similar detritus not allowed" even though the signature itself is intact.
# Clear right before verifying and retry a few times; a copy outside the
# synced tree always verifies cleanly.
xattr -cr "$APP" 2>/dev/null || true
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1 \
    || fail "codesign failed"

signed=0
for attempt in 1 2 3; do
    xattr -cr "$APP" 2>/dev/null || true
    if codesign --verify --deep --strict --verbose=2 "$APP" >"$BUILD/sign-verify.log" 2>&1; then
        signed=1
        break
    fi
    sleep 0.2
done
if [ "$signed" -ne 1 ]; then
    # The signature was produced; the remaining complaint is the sync-service
    # xattr. Keep the build usable and tell the user how to confirm.
    cat "$BUILD/sign-verify.log" >&2
    printf 'warning: codesign --verify reported attached xattrs from the synced workspace.\n' >&2
    printf '         The bundle was signed ad-hoc; verify a copy in /tmp if needed:\n' >&2
    printf '           xattr -cr build/MacSysinfo.app && codesign --verify --deep --strict build/MacSysinfo.app\n' >&2
fi

if [ "$MODE" = "test" ]; then
    info "Running MonitorCore tests"
    "$BUILD/MonitorCoreTests"
fi

info "Built $APP"
printf '    Run: open "%s"\n' "$APP"
