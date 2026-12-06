#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="SwiftPane"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
USER_APPS_BUNDLE="$HOME/Applications/${APP_NAME}.app"
INSTALL_LOCAL="${INSTALL_LOCAL:-0}"

cd "$PROJECT_DIR"

echo "==> Building Release binary for ${APP_NAME} v${VERSION}..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"

echo "==> Assembling ${APP_NAME}.app bundle..."
mkdir -p "$DIST_DIR"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"

# Generate custom Liquid Glass App Icon (.icns)
ICONSET_ROOT="$(mktemp -d)"
ICONSET_DIR="$ICONSET_ROOT/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
trap 'rm -rf "$ICONSET_ROOT"' EXIT

swift - "$ICONSET_DIR" << 'SWIFT_ICON'
import AppKit
import CoreGraphics

let outDir = CommandLine.arguments[1]
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px)
    let pad = s * 0.08
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = rect.width * 0.225

    // Clean Flat Graphite Rounded Squircle Base
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    ctx.setFillColor(CGColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0))
    ctx.fill(rect)

    // Subtle Crisp Outer Rim
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // Inner Frosted Glass Surface
    let cardInset = s * 0.21
    let cardRect = CGRect(x: cardInset, y: cardInset, width: s - cardInset * 2, height: s - cardInset * 2)
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cardRect.width * 0.24, cornerHeight: cardRect.width * 0.24, transform: nil)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
    ctx.addPath(cardPath)
    ctx.fillPath()

    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.36))
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.addPath(cardPath)
    ctx.strokePath()

    // Sharp Monochrome Play Chevron
    let playPath = CGMutablePath()
    let cx = s * 0.52
    let cy = s * 0.50
    let r = s * 0.15
    playPath.move(to: CGPoint(x: cx - r * 0.65, y: cy + r * 0.85))
    playPath.addLine(to: CGPoint(x: cx + r * 0.95, y: cy))
    playPath.addLine(to: CGPoint(x: cx - r * 0.65, y: cy - r * 0.85))
    playPath.closeSubpath()
    ctx.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 0.96))
    ctx.addPath(playPath)
    ctx.fillPath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    try! pngData.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
}
SWIFT_ICON

iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat << PLIST > "$APP_BUNDLE/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lahiruchathuranga.${APP_NAME}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
</dict>
</plist>
PLIST

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"

echo "==> Packaged successfully: $APP_BUNDLE"

if [[ "$INSTALL_LOCAL" == "1" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$USER_APPS_BUNDLE"
    cp -R "$APP_BUNDLE" "$USER_APPS_BUNDLE"
    echo "==> Installed locally to: $USER_APPS_BUNDLE"
fi
