#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="SwiftDen"
VERSION="${VERSION:-1.7.2}"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"
VOLUME_NAME="${APP_NAME} ${VERSION}"

# Build the release .app bundle first
VERSION="$VERSION" zsh "$SCRIPT_DIR/package_app.sh"

echo "==> Creating styled installable DMG: $DMG_PATH..."
WORK_DIR="$(mktemp -d)"
STAGING_DIR="$WORK_DIR/staging"
RW_DMG="$WORK_DIR/${APP_NAME}-rw.dmg"
MOUNT_POINT="/Volumes/${VOLUME_NAME}"
mkdir -p "$STAGING_DIR/.background"

cleanup() {
    if [[ -d "$MOUNT_POINT" ]]; then
        hdiutil detach "$MOUNT_POINT" -quiet -force 2>/dev/null || true
    fi
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

cp -R "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

# Generate sleek Retina (1200x760 @2x for 600x380 window) DMG installer background
BG_PNG="$STAGING_DIR/.background/background.png"
swift - "$BG_PNG" "$VERSION" << 'SWIFT_BG'
import AppKit
import CoreGraphics

let outPath = CommandLine.arguments[1]
let version = CommandLine.arguments[2]
let w = 1200
let h = 760

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: w,
    pixelsHigh: h,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = NSSize(width: 600, height: 380)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Deep midnight slate backdrop
let colors = [
    CGColor(red: 0.08, green: 0.09, blue: 0.13, alpha: 1.0),
    CGColor(red: 0.05, green: 0.07, blue: 0.11, alpha: 1.0)
] as CFArray
if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 380), end: CGPoint(x: 600, y: 0), options: [])
}

// Subtle dashed arrow between SwiftDen.app (x=175) and Applications (x=425) at y=185
ctx.saveGState()
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.32))
ctx.setLineWidth(2.5)
ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 258, y: 185))
ctx.addLine(to: CGPoint(x: 340, y: 185))
ctx.strokePath()

ctx.move(to: CGPoint(x: 328, y: 196))
ctx.addLine(to: CGPoint(x: 342, y: 185))
ctx.addLine(to: CGPoint(x: 328, y: 174))
ctx.strokePath()
ctx.restoreGState()

// Subtitle prompt at bottom
let title = "Drag SwiftDen into Applications" as NSString
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 13, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.72)
]
let titleSize = title.size(withAttributes: titleAttrs)
title.draw(at: NSPoint(x: (600 - titleSize.width) / 2, y: 42), withAttributes: titleAttrs)

let ver = "SwiftDen v\(version)" as NSString
let verAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.38)
]
let verSize = ver.size(withAttributes: verAttrs)
ver.draw(at: NSPoint(x: (600 - verSize.width) / 2, y: 22), withAttributes: verAttrs)

NSGraphicsContext.restoreGraphicsState()

let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: outPath))
SWIFT_BG

# Copy custom volume icon
cp "$APP_BUNDLE/Contents/Resources/AppIcon.icns" "$STAGING_DIR/.VolumeIcon.icns"

# Create temporary read-write DMG to apply Finder window styling & icon positions
hdiutil create \
    -volname "$VOLUME_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    "$RW_DMG"

hdiutil attach "$RW_DMG" -mountpoint "$MOUNT_POINT" -nobrowse -quiet

# Mark volume as having a custom icon if SetFile is installed
if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "$MOUNT_POINT" || true
fi

# Style Finder window (non-fatal if Finder automation isn't available in headless environments)
osascript << APPLESCRIPT 2>/dev/null || true
tell application "Finder"
    tell disk "${VOLUME_NAME}"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {240, 180, 840, 560}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        set background picture of viewOptions to file ".background:background.png"
        set position of item "${APP_NAME}.app" of container window to {175, 195}
        set position of item "Applications" of container window to {425, 195}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT

sync
hdiutil detach "$MOUNT_POINT" -quiet

rm -f "$DMG_PATH"
hdiutil convert "$RW_DMG" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$DMG_PATH"

# Sign the DMG itself when a Developer ID identity is provided
if [[ -n "${CODESIGN_IDENTITY:-}" && "${CODESIGN_IDENTITY}" != "-" ]]; then
    echo "==> Signing DMG with ${CODESIGN_IDENTITY}..."
    codesign --force --timestamp --sign "$CODESIGN_IDENTITY" "$DMG_PATH"
fi

# Optional notarization when NOTARIZE_PROFILE is configured
if [[ -n "${NOTARIZE_PROFILE:-}" ]]; then
    echo "==> Submitting DMG for Apple notarization (profile: $NOTARIZE_PROFILE)..."
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARIZE_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
fi

echo "==> DMG ready: $DMG_PATH"
shasum -a 256 "$DMG_PATH"
