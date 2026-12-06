#!/bin/zsh
set -euo pipefail

# Turnkey Developer ID signing, Apple notarization, and stapling for SwiftPane.dmg
#
# One-time setup:
#   1. In Xcode -> Settings -> Accounts -> Manage Certificates -> "+" -> Developer ID Application
#   2. Create an app-specific password at https://appleid.apple.com
#   3. Store notarization credentials in your Keychain once:
#        xcrun notarytool store-credentials "SwiftPaneNotary" \
#          --apple-id "you@example.com" \
#          --team-id "YOUR_TEAM_ID" \
#          --password "xxxx-xxxx-xxxx-xxxx"
#
# Then run:
#   VERSION=1.4.0 NOTARIZE_PROFILE="SwiftPaneNotary" zsh Scripts/notarize_release.sh

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VERSION="${VERSION:-1.4.0}"
NOTARIZE_PROFILE="${NOTARIZE_PROFILE:-SwiftPaneNotary}"

# Auto-detect Developer ID Application identity unless explicitly provided
IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application:/ { print $2; exit }')"
fi

if [[ -z "$IDENTITY" ]]; then
    echo "error: No 'Developer ID Application' certificate found in Keychain." >&2
    echo "       Create one in Xcode -> Settings -> Accounts -> Manage Certificates -> '+' -> Developer ID Application." >&2
    exit 1
fi

echo "==> Using Developer ID identity: $IDENTITY"
echo "==> Using notarytool profile:    $NOTARIZE_PROFILE"

CODESIGN_IDENTITY="$IDENTITY" \
NOTARIZE_PROFILE="$NOTARIZE_PROFILE" \
VERSION="$VERSION" \
INSTALL_LOCAL=1 \
zsh "$SCRIPT_DIR/create_dmg.sh"

DMG_PATH="$PROJECT_DIR/dist/SwiftPane-${VERSION}.dmg"
echo "==> Verifying Gatekeeper assessment..."
spctl --assess --type open --context context:primary-signature -v "$DMG_PATH" || true
echo "==> Notarized DMG ready: $DMG_PATH"
