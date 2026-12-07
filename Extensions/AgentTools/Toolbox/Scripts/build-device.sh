#!/usr/bin/env bash
# Build one agent-tool extension of this folder on the device itself, with the
# bootstrap's swiftc, and sign it so it runs: the fast loop while writing a
# tool. CI builds the shipped packages with SwiftPM instead
# (Scripts/build-agent-tools.sh), which needs a Mac.
#
#   Scripts/build-device.sh <target|all> [--print-path]
#
# Targets: package-inspector, images, translations, binaries, probe.
# The binary lands in ${TOOLBOX_CACHE:-~/Documents/.apelin-tools/toolbox}/bin/
# and its path is printed with --print-path (the build's own chatter goes to
# stderr).
#
# Two things the device's Swift 5.9.2 needs and CI's Swift 6 does not:
#   - the shared wire code in Packages/ApelinToolHost uses trailing commas in
#     argument lists (Swift 6.1+), so it is copied and stripped here;
#   - `__isPlatformVersionAtLeast` is left to dyld, which has it.

set -Eeuo pipefail
export LC_ALL=C

root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
repository_root="$(cd -- "$root/../../.." && pwd -P)"
cache="${TOOLBOX_CACHE:-$HOME/Documents/.apelin-tools/toolbox}"
deployment_target=16.0

target="${1:-}"
print_path=0
[[ "${2:-}" == "--print-path" ]] && print_path=1
if [[ -z "$target" ]]; then
    echo "usage: $0 <package-inspector|images|translations|binaries|probe|all> [--print-path]" >&2
    exit 64
fi

if [[ -z "${SDK:-}" ]]; then
    SDK="$(ls -d "$HOME/Documents/wiki.qaq.apelin/SDKs"/iphoneos*/ 2>/dev/null | sed 's:/$::' | sort -V | tail -n 1)"
fi
if [[ -z "${SDK:-}" || ! -d "$SDK" ]]; then
    echo "error: no iPhoneOS SDK found; set SDK=<path to an iphoneos SDK>" >&2
    exit 69
fi

mkdir -p "$cache/src/core" "$cache/src/extension" "$cache/lib" "$cache/bin"

# Swift 6.1 allows a trailing comma before a closing parenthesis; 5.9.2 does
# not. Stripping it changes no meaning, and both compilers accept the result.
strip_trailing_commas() {
    perl -0pe 's/,([ \t]*\n[ \t]*\))/$1/g; s/,\)/)/g' "$1"
}

# Copies the shared wire sources into the cache, stripped. Sets
# shared_changed=1 when anything differs from what is already there, which is
# what makes the static library be built again.
shared_changed=0
copy_shared() {
    local source_directory="$1" destination="$2"
    mkdir -p "$destination"
    for file in "$source_directory"/*.swift; do
        local name
        name="$(basename "$file")"
        strip_trailing_commas "$file" >"$destination/.$name.new"
        if [[ -f "$destination/$name" ]] && cmp -s "$destination/.$name.new" "$destination/$name"; then
            rm -f "$destination/.$name.new"
        else
            mv -f "$destination/.$name.new" "$destination/$name"
            shared_changed=1
        fi
    done
}

copy_shared "$repository_root/Packages/ApelinToolHost/Sources/ApelinToolCore" "$cache/src/core"
copy_shared "$repository_root/Packages/ApelinToolHost/Sources/ApelinToolExtension" "$cache/src/extension"

if [[ ! -f "$cache/lib/libApelinToolCore.a" || "$shared_changed" -ne 0 ]]; then
    echo "building the shared wire module…" >&2
    swiftc -target "arm64-apple-ios$deployment_target" -sdk "$SDK" -O \
        -module-name ApelinToolCore \
        -emit-module -emit-module-path "$cache/lib/ApelinToolCore.swiftmodule" \
        -emit-library -static -o "$cache/lib/libApelinToolCore.a" \
        "$cache"/src/core/*.swift >&2
fi

# <binary name>|<module>|<source folders>
specification() {
    case "$1" in
    probe) echo "apelin-toolbox-probe|ToolboxProbe|Sources/ToolboxSupport Sources/ScaffoldProbe" ;;
    package-inspector) echo "apelin-package-inspector|PackageInspectorMain|Sources/ToolboxSupport Sources/PackageTools Sources/apelin-package-inspector" ;;
    images) echo "apelin-image-tools|ImageToolsMain|Sources/ToolboxSupport Sources/ImageTools Sources/apelin-image-tools" ;;
    translations) echo "apelin-translation-tools|TranslationToolsMain|Sources/ToolboxSupport Sources/TranslationTools Sources/apelin-translation-tools" ;;
    binaries) echo "apelin-binary-tools|BinaryToolsMain|Sources/ToolboxSupport Sources/BinaryTools Sources/apelin-binary-tools" ;;
    *) return 1 ;;
    esac
}

build_one() {
    local name module folders entry binary
    IFS='|' read -r name module folders <<<"$(specification "$1")" || {
        echo "error: unknown target $1" >&2
        exit 64
    }
    local sources=()
    for entry in $folders; do
        if [[ ! -d "$root/$entry" ]]; then
            echo "error: $entry is missing" >&2
            exit 66
        fi
        local file
        for file in "$root/$entry"/*.swift; do
            sources+=("$file")
        done
    done
    if [[ "${#sources[@]}" -eq 0 ]]; then
        echo "error: $folders holds no Swift file" >&2
        exit 66
    fi
    binary="$cache/bin/$name"
    echo "building $name…" >&2
    swiftc -target "arm64-apple-ios$deployment_target" -sdk "$SDK" -O \
        -module-name "$module" \
        -I "$cache/lib" -L "$cache/lib" -lApelinToolCore \
        -Xlinker -undefined -Xlinker dynamic_lookup \
        -framework CoreGraphics -framework ImageIO \
        -o "$binary" \
        "${sources[@]}" "$cache"/src/extension/*.swift >&2 || {
        echo "error: swiftc could not build $name" >&2
        exit 65
    }
    ldid -S"$root/Scripts/dev-entitlements.plist" "$binary" || {
        echo "error: signing $binary failed" >&2
        exit 65
    }
    echo "$binary"
}

targets=()
case "$target" in
all) targets=(package-inspector images translations binaries) ;;
*) targets=("$target") ;;
esac

for one in "${targets[@]}"; do
    binary="$(build_one "$one")"
    if [[ "$print_path" -eq 1 ]]; then
        printf '%s\n' "$binary"
    fi
done