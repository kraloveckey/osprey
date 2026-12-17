#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Osprey"
# Single source of truth for the version: Cargo.toml
VERSION="$(grep -m1 '^version' Cargo.toml | cut -d'"' -f2)"
DIST_DIR="dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

CLI_BUILD_DIR="${CARGO_TARGET_DIR:-target}"
SWIFT_BUILD_DIR="${OSPREY_SWIFT_BUILD_DIR:-${TMPDIR:-/tmp}/osprey-macos-build}"
swift_args=(--package-path macos --scratch-path "$SWIFT_BUILD_DIR" -c release)
cli_bins=()
case "${1:-}" in
    --universal)
        swift_args+=(--arch arm64 --arch x86_64)
        for target in aarch64-apple-darwin x86_64-apple-darwin; do
            cargo build --locked --release --bin osprey --target "$target" --target-dir "$CLI_BUILD_DIR"
            cli_bins+=("$CLI_BUILD_DIR/$target/release/osprey")
        done
        ;;
    "")
        cargo build --locked --release --bin osprey --target-dir "$CLI_BUILD_DIR"
        cli_bins+=("$CLI_BUILD_DIR/release/osprey")
        ;;
    *) echo "Usage: $0 [--universal]" >&2; exit 2 ;;
esac

echo "==> Building native Swift macOS app..."
swift build "${swift_args[@]}" --product Osprey
swift_bin="$(swift build "${swift_args[@]}" --show-bin-path)/Osprey"
test -x "$swift_bin"

echo "==> Packaging $APP_NAME.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"
cp "$swift_bin" "$MACOS/Osprey"
if [[ "${#cli_bins[@]}" == 2 ]]; then
    xcrun lipo -create "${cli_bins[@]}" -output "$MACOS/osprey-cli"
    for binary in "$MACOS/Osprey" "$MACOS/osprey-cli"; do
        xcrun lipo "$binary" -verify_arch arm64
        xcrun lipo "$binary" -verify_arch x86_64
    done
    codesign --force --sign - "$MACOS/osprey-cli"
else
    cp "${cli_bins[0]}" "$MACOS/osprey-cli"
fi

# Copy AppIcon.icns
if [ -f "assets/AppIcon.icns" ]; then
    cp assets/AppIcon.icns "$RESOURCES/AppIcon.icns"
fi

# Create Info.plist
cat <<EOF > "$CONTENTS/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Osprey</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.kraloveckey.osprey</string>
    <key>CFBundleName</key>
    <string>Osprey</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>12</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

chmod +x "$MACOS/Osprey"
chmod +x "$MACOS/osprey-cli"

# Ad-hoc sign for local execution and notification center authorization
codesign --force --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Successfully created $APP_BUNDLE (v$VERSION)"
