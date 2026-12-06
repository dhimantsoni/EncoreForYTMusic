#!/bin/bash
#
#  make-dmg.sh
#  Encore
#
#  Created by Dhimant Soni on 12/3/26.
#
# Builds Encore-<version>.dmg: a Release build with yt-dlp and deno inside
# (Encore.app/Contents/Helpers), signed with the same certificate as the app.
#
#   scripts/make-dmg.sh                      # from the YTMusicClient folder
#   YTDLP_VERSION=2026.12.01 scripts/make-dmg.sh
#   RELEASE=0.0.1-alpha scripts/make-dmg.sh     # names it Encore-0.0.1-alpha.dmg
#
# With RELEASE set it also signs the DMG for Sparkle (with the EdDSA key in this Mac's
# Keychain, account "encore") and adds it to appcast.xml, linked to the GitHub release
# of the same tag. Release notes come from NOTES (default notes/<RELEASE>.md, Markdown).
# Every release needs a higher build number (CURRENT_PROJECT_VERSION) than the last:
# that's what Sparkle compares. To try an update locally:
#
#   CURRENT_PROJECT_VERSION=3 RELEASE=test-3 APPCAST=/tmp/feed/appcast.xml \
#       DOWNLOAD_URL=http://localhost:8765/ scripts/make-dmg.sh
#
# The tools come from their official GitHub releases and must match the checksums
# those releases publish. Downloads are kept in Encore/build/vendor for next time.
set -euo pipefail

YTDLP_VERSION="${YTDLP_VERSION:-2026.11.23}"
DENO_VERSION="${DENO_VERSION:-2.9.8}"
DENO_TARGET="aarch64-apple-darwin"   # Apple Silicon only (saves ~40 MB)
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"

cd "$(dirname "$0")/.."
BUILD=Encore/build
VENDOR="$BUILD/vendor"
ARCHIVE="$BUILD/Encore.xcarchive"
STAGE="$BUILD/dmg"
mkdir -p "$VENDOR"

# Downloads $2 to $1 once.
fetch() { [ -s "$1" ] || curl -fsSL --retry 3 -o "$1" "$2"; }
# Checks file $1 against the hex SHA-256 $2.
verify() {
    local actual; actual=$(shasum -a 256 "$1" | cut -d' ' -f1)
    if [ "$actual" != "$2" ]; then
        echo "error: $1 doesn't match its published checksum; deleting it." >&2
        rm -f "$1"; exit 1
    fi
}

echo "› yt-dlp $YTDLP_VERSION"
YT_URL="https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION"
fetch "$VENDOR/yt-dlp-$YTDLP_VERSION" "$YT_URL/yt-dlp_macos"
fetch "$VENDOR/yt-dlp-$YTDLP_VERSION.sums" "$YT_URL/SHA2-256SUMS"
verify "$VENDOR/yt-dlp-$YTDLP_VERSION" "$(awk '$2 == "yt-dlp_macos" {print $1}' "$VENDOR/yt-dlp-$YTDLP_VERSION.sums")"

echo "› deno $DENO_VERSION"
DENO_ZIP="deno-$DENO_TARGET.zip"
DENO_URL="https://github.com/denoland/deno/releases/download/v$DENO_VERSION"
fetch "$VENDOR/deno-$DENO_VERSION.zip" "$DENO_URL/$DENO_ZIP"
fetch "$VENDOR/deno-$DENO_VERSION.zip.sha256sum" "$DENO_URL/$DENO_ZIP.sha256sum"
verify "$VENDOR/deno-$DENO_VERSION.zip" "$(awk '{print $1; exit}' "$VENDOR/deno-$DENO_VERSION.zip.sha256sum")"
rm -rf "$VENDOR/deno-$DENO_VERSION" && unzip -q -o "$VENDOR/deno-$DENO_VERSION.zip" -d "$VENDOR/deno-$DENO_VERSION"

echo "› Release build"
rm -rf "$ARCHIVE"
OVERRIDES=()
[ -n "${MARKETING_VERSION:-}" ] && OVERRIDES+=("MARKETING_VERSION=$MARKETING_VERSION")
[ -n "${CURRENT_PROJECT_VERSION:-}" ] && OVERRIDES+=("CURRENT_PROJECT_VERSION=$CURRENT_PROJECT_VERSION")
xcodebuild -project Encore/Encore.xcodeproj -scheme Encore -configuration Release \
    -derivedDataPath "$BUILD" -archivePath "$ARCHIVE" -quiet archive ${OVERRIDES[@]+"${OVERRIDES[@]}"}

rm -rf "$STAGE" && mkdir -p "$STAGE"
APP="$STAGE/Encore.app"
cp -R "$ARCHIVE/Products/Applications/Encore.app" "$APP"

echo "› Bundling the tools"
HELPERS="$APP/Contents/Helpers"
mkdir -p "$HELPERS"
install -m 755 "$VENDOR/yt-dlp-$YTDLP_VERSION" "$HELPERS/yt-dlp"
install -m 755 "$VENDOR/deno-$DENO_VERSION/deno" "$HELPERS/deno"
# Versions go in Resources: Helpers may hold only signed programs.
echo "$YTDLP_VERSION" > "$APP/Contents/Resources/yt-dlp.version"
echo "$DENO_VERSION" > "$APP/Contents/Resources/deno.version"

# Their licenses travel with them (deno's MIT license requires it).
LICENSES="$APP/Contents/Resources/Licenses"
mkdir -p "$LICENSES"
fetch "$VENDOR/deno-$DENO_VERSION.LICENSE.md" "https://raw.githubusercontent.com/denoland/deno/v$DENO_VERSION/LICENSE.md"
fetch "$VENDOR/yt-dlp-$YTDLP_VERSION.LICENSE" "https://raw.githubusercontent.com/yt-dlp/yt-dlp/$YTDLP_VERSION/LICENSE"
fetch "$VENDOR/yt-dlp-$YTDLP_VERSION.THIRD_PARTY" "https://raw.githubusercontent.com/yt-dlp/yt-dlp/$YTDLP_VERSION/THIRD_PARTY_LICENSES.txt"
cp "$VENDOR/deno-$DENO_VERSION.LICENSE.md" "$LICENSES/deno LICENSE.md"
cp "$VENDOR/yt-dlp-$YTDLP_VERSION.LICENSE" "$LICENSES/yt-dlp LICENSE.txt"
cp "$VENDOR/yt-dlp-$YTDLP_VERSION.THIRD_PARTY" "$LICENSES/yt-dlp THIRD_PARTY_LICENSES.txt"

# The release's name, for Settings → General → Version.
[ -n "${RELEASE:-}" ] && plutil -replace EncoreRelease -string "$RELEASE" "$APP/Contents/Info.plist"

echo "› Signing"
# The certificate Xcode signed the app with (read fully: an early exit would break the pipe).
SIGNATURE=$(codesign -dvv "$APP" 2>&1)
IDENTITY=$(printf '%s\n' "$SIGNATURE" | sed -n 's/^Authority=//p' | sed -n 1p)
codesign --force --sign "$IDENTITY" "$HELPERS/yt-dlp" "$HELPERS/deno"
codesign --force --sign "$IDENTITY" --preserve-metadata=identifier,entitlements,requirements,flags "$APP"
codesign --verify --strict --deep "$APP"
echo "  signed by $IDENTITY"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
BUILD_NUMBER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
DMG="$BUILD/Encore-${RELEASE:-$VERSION-$BUILD_NUMBER}.dmg"

echo "› Disk image"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Encore ${RELEASE:-$VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
echo "✓ $DMG ($(du -h "$DMG" | cut -f1 | xargs))"

[ -n "${RELEASE:-}" ] || exit 0
echo "› Appcast"
SIGN_UPDATE="$BUILD/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
# Prints: sparkle:edSignature="…" length="…"
ENCLOSURE=$("$SIGN_UPDATE" --account encore "$DMG")
NOTES="${NOTES:-notes/$RELEASE.md}"
python3 -I scripts/appcast.py "${APPCAST:-appcast.xml}" \
    --build "$BUILD_NUMBER" --release "$RELEASE" --minimum-system "$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$APP/Contents/Info.plist")" \
    --url "${DOWNLOAD_URL:-https://github.com/dhimantsoni/EncoreForYTMusic/releases/download/$RELEASE/}$(basename "$DMG")" \
    --enclosure "$ENCLOSURE" --notes "$NOTES"
echo "✓ ${APPCAST:-appcast.xml}: $RELEASE (build $BUILD_NUMBER). Publish the GitHub release first, then merge this."
