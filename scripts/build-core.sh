#!/usr/bin/env bash
# Builds voffice-core for the Mac and makes it ready for the VofficeKit Swift package:
#   1. the documents-ffi static library for Apple silicon and Intel, joined into one universal library;
#   2. the UniFFI Swift bindings, from an unstripped host build (UniFFI reads the interface from its symbols);
#   3. an XCFramework (library + C header + module map) that Package.swift uses as a binary target.
#
#   usage: scripts/build-core.sh            (release, both architectures)
#          CORE_PROFILE=debug scripts/build-core.sh   (faster, for development)
#          RUST_TARGETS=aarch64-apple-darwin scripts/build-core.sh   (one architecture)
#
# The core checkout is the voffice-core submodule, or $VOFFICE_CORE_DIR (for core changes that are not pushed yet).
# Outputs are not committed: Packages/VofficeKit/Generated/ and Packages/VofficeKit/Sources/VofficeCore/DocumentsFFI.swift.
# Needs: macOS with Xcode (xcodebuild, lipo), rustup.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="${VOFFICE_CORE_DIR:-$ROOT/voffice-core}"
RUST="$CORE/rust"
PKG="$ROOT/Packages/VofficeKit"
GEN="$PKG/Generated"
SWIFT_OUT="$PKG/Sources/VofficeCore/DocumentsFFI.swift"
PROFILE="${CORE_PROFILE:-release}"
TARGETS="${RUST_TARGETS:-aarch64-apple-darwin x86_64-apple-darwin}"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

fail() { echo "build-core: $1" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "this script builds for macOS and runs on a Mac (found $(uname -s))"
[ -f "$RUST/Cargo.toml" ] || fail "no voffice-core checkout at $CORE. Run: git submodule update --init"
command -v cargo >/dev/null 2>&1 || fail "cargo not found. Install Rust with rustup (https://rustup.rs)"
command -v xcodebuild >/dev/null 2>&1 || fail "xcodebuild not found. Install Xcode"

cd "$RUST"   # rustup reads the pinned toolchain from rust/rust-toolchain.toml here
rustup show active-toolchain >/dev/null 2>&1 || rustup toolchain install

flag=""; dir="debug"
if [ "$PROFILE" = "release" ]; then flag="--release"; dir="release"; fi

libs=()
for t in $TARGETS; do
  rustup target add "$t" >/dev/null
  echo "build-core: building documents-ffi ($PROFILE) for $t"
  cargo build -q -p documents-ffi --lib $flag --target "$t"
  libs+=("target/$t/$dir/libdocuments_ffi.a")
done

# The bindings come from the unstripped host debug library, like build-host.sh does for Kotlin.
echo "build-core: generating Swift bindings"
cargo build -q -p documents-ffi --lib
host_lib="target/debug/libdocuments_ffi.dylib"
[ -f "$host_lib" ] || fail "the host build produced no $host_lib"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cargo run -q -p uniffi-bindgen -- generate --library "$host_lib" --language swift --out-dir "$work/swift" --no-format
[ -f "$work/swift/documents_ffi.swift" ] || fail "binding generation produced no documents_ffi.swift"

mkdir -p "$work/lib" "$work/headers"
lipo -create "${libs[@]}" -output "$work/lib/libdocuments_ffi.a"
cp "$work/swift/documents_ffiFFI.h" "$work/headers/"
cat > "$work/headers/module.modulemap" <<'EOF'
module documents_ffiFFI {
    header "documents_ffiFFI.h"
    export *
}
EOF

rm -rf "$GEN/documents_ffiFFI.xcframework"
mkdir -p "$GEN"
xcodebuild -create-xcframework -library "$work/lib/libdocuments_ffi.a" -headers "$work/headers" \
  -output "$GEN/documents_ffiFFI.xcframework" >/dev/null
cp "$work/swift/documents_ffi.swift" "$SWIFT_OUT"
cp "$CORE/VERSION" "$GEN/CORE_VERSION"
echo "build-core: done (core $(cat "$CORE/VERSION"), $(lipo -archs "$work/lib/libdocuments_ffi.a"))"
