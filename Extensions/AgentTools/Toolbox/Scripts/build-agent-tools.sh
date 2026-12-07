#!/usr/bin/env bash
# Build the four toolbox extensions for iPhoneOS arm64 and package each as a
# roothide and a rootless .deb, verified.
#
#   Scripts/build-agent-tools.sh [output-directory]
#
# Output defaults to build/Packages under this folder. SCRATCH_PATH (default
# /private/tmp/apelin-toolbox-spm) holds SwiftPM's build; spelled /private/tmp,
# never /tmp, so prefix maps match what the compiler sees.
# CONFIGURATION=Debug keeps symbols and source paths for a device test.

set -Eeuo pipefail

extension_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
repository_root="$(cd -- "$extension_root/../../.." && pwd -P)"
output_directory="${1:-$extension_root/build/Packages}"
scratch_path="${SCRATCH_PATH:-/private/tmp/apelin-toolbox-spm}"
configuration="${CONFIGURATION:-Release}"
deployment_target=16.0

for required in dpkg-deb ldid xcrun; do
    command -v "$required" >/dev/null || {
        echo "error: $required is required (install it with your preferred package manager)" >&2
        exit 69
    }
done

sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
case "$configuration" in
Release) swift_configuration=release ;;
Debug) swift_configuration=debug ;;
*) echo "error: CONFIGURATION must be Release or Debug, not $configuration" >&2; exit 64 ;;
esac

# No build path may survive into a shipped binary: Swift's #file and debug
# info map the repository and the scratch directory away.
prefix_maps=()
for private_path in "$repository_root" "$scratch_path"; do
    prefix_maps+=(-Xswiftc -file-prefix-map -Xswiftc "$private_path=.")
    prefix_maps+=(-Xcc "-ffile-prefix-map=$private_path=.")
    prefix_maps+=(-Xcxx "-ffile-prefix-map=$private_path=.")
done

swift_args=(
    --package-path "$extension_root"
    --scratch-path "$scratch_path"
    --configuration "$swift_configuration"
    --sdk "$sdk"
    --triple "arm64-apple-ios$deployment_target"
)
# <product> <packaging folder>: the same name on both sides, but written
# out, so a renamed product cannot quietly ship another tool's manifest.
products=(
    apelin-package-inspector:package-inspector
    apelin-image-tools:images
    apelin-translation-tools:translations
    apelin-binary-tools:binaries
)
for entry in "${products[@]}"; do
    swift build "${swift_args[@]}" --product "${entry%%:*}" "${prefix_maps[@]}"
done

binaries="$(swift build "${swift_args[@]}" --show-bin-path)"

mkdir -p "$output_directory"
for flavor in roothide rootless; do
    for entry in "${products[@]}"; do
        CONFIGURATION="$configuration" \
            "$extension_root/Scripts/package-agent-tool.sh" "${entry#*:}" "$binaries/${entry%%:*}" "$flavor" "$output_directory"
    done
done