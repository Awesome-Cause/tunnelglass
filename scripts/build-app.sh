#!/usr/bin/env bash
# Builds build/Tunnelglass.app (universal, ad-hoc signed unless SIGN_IDENTITY is set).
#   scripts/build-app.sh                  # release, arm64 + x86_64
#   ARCHS=arm64 scripts/build-app.sh      # faster local build
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHS=${ARCHS:-"arm64 x86_64"}
arch_flags=()
for arch in $ARCHS; do arch_flags+=(--arch "$arch"); done

swift build -c release "${arch_flags[@]}"
bin_dir=$(swift build -c release "${arch_flags[@]}" --show-bin-path)

app=build/Tunnelglass.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/Tunnelglass" "$app/Contents/MacOS/Tunnelglass"
cp Resources/Info.plist "$app/Contents/Info.plist"
# The icon is drawn by scripts/make-icon.swift; rerun that when the artwork changes.
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

codesign --force --options runtime --timestamp=none --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/Tunnelglass"))"
