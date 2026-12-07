#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="SwiftDen"
VERSION="${VERSION:-1.7.2}"
BUILD_NUMBER="${BUILD_NUMBER:-17}"
DIST_DIR="$PROJECT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
USER_APPS_BUNDLE="$HOME/Applications/${APP_NAME}.app"
INSTALL_LOCAL="${INSTALL_LOCAL:-0}"

cd "$PROJECT_DIR"

echo "==> Building Release binary for ${APP_NAME} v${VERSION}..."
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="${BIN_DIR}/${APP_NAME}"
PROBE_PATH="${BIN_DIR}/SwiftDenPreviewProbe"

echo "==> Assembling ${APP_NAME}.app bundle..."
mkdir -p "$DIST_DIR"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
if [[ -x "$PROBE_PATH" ]]; then
    cp "$PROBE_PATH" "$APP_BUNDLE/Contents/MacOS/SwiftDenPreviewProbe"
    chmod +x "$APP_BUNDLE/Contents/MacOS/SwiftDenPreviewProbe"
fi

# Generate macOS Squircle Liquid Glass App Icon (.icns) from Resources/AppIconSource.png
ICON_SOURCE="$PROJECT_DIR/Resources/AppIconSource.png"
ICONSET_ROOT="$(mktemp -d)"
ICONSET_DIR="$ICONSET_ROOT/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
trap 'rm -rf "$ICONSET_ROOT"' EXIT

swift - "$ICON_SOURCE" "$ICONSET_DIR" "$PROJECT_DIR/Resources/AppIcon.png" << 'SWIFT_ICON'
import AppKit
import CoreGraphics

let sourcePath = CommandLine.arguments[1]
let outDir = CommandLine.arguments[2]
let previewOutPath = CommandLine.arguments[3]

guard let sourceImage = NSImage(contentsOfFile: sourcePath),
      let sourceCG = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("error: failed to load icon source at \(sourcePath)\n", stderr)
    exit(1)
}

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
    ctx.interpolationQuality = .high

    let s = CGFloat(px)
    // Standard macOS Dock icon outer padding (~9.5% on each side)
    let pad = s * 0.095
    let rect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = rect.width * 0.2237
    let squirclePath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Soft native macOS Dock drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.016),
        blur: s * 0.032,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.34)
    )
    ctx.setFillColor(CGColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1.0))
    ctx.addPath(squirclePath)
    ctx.fillPath()
    ctx.restoreGState()

    // Clip artwork cleanly to squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()
    ctx.draw(sourceCG, in: rect)

    // Subtle Liquid Glass specular inner rim
    let rimInset = max(0.5, s * 0.004)
    let rimRect = rect.insetBy(dx: rimInset, dy: rimInset)
    let rimPath = CGPath(
        roundedRect: rimRect,
        cornerWidth: max(1.0, radius - rimInset),
        cornerHeight: max(1.0, radius - rimInset),
        transform: nil
    )
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(max(0.75, s * 0.008))
    ctx.addPath(rimPath)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    try! pngData.write(to: URL(fileURLWithPath: "\(outDir)/\(filename)"))
    if px == 1024 {
        try! pngData.write(to: URL(fileURLWithPath: previewOutPath))
    }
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
ENTITLEMENTS_PATH="$PROJECT_DIR/Resources/SwiftDen.entitlements"
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    if [[ -x "$APP_BUNDLE/Contents/MacOS/SwiftDenPreviewProbe" ]]; then
        codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS_PATH" --sign "$SIGN_IDENTITY" "$APP_BUNDLE/Contents/MacOS/SwiftDenPreviewProbe"
    fi
    codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS_PATH" --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
    codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "==> Packaged successfully: $APP_BUNDLE"

if [[ "$INSTALL_LOCAL" == "1" ]]; then
    mkdir -p "$HOME/Applications"
    rm -rf "$USER_APPS_BUNDLE"
    cp -R "$APP_BUNDLE" "$USER_APPS_BUNDLE"
    echo "==> Installed locally to: $USER_APPS_BUNDLE"
fi
