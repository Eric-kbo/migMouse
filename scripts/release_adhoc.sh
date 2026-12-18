#!/bin/zsh

set -euo pipefail

ROOT_DIR="${0:A:h:h}"
PLIST_PATH="$ROOT_DIR/MigMouse/Supporting/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST_PATH")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST_PATH")"
if [[ ! "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' || ! "$BUILD" =~ '^[0-9]+$' ]]; then
  echo "Info.plist contains an invalid release version or build number." >&2
  exit 1
fi

# Keep these artifacts separate from previously notarized releases.
OUTPUT_DIR="$ROOT_DIR/dist/v$VERSION-adhoc"
ZIP_NAME="MigMouse-v$VERSION-adhoc.zip"
ZIP_PATH="$OUTPUT_DIR/$ZIP_NAME"
DERIVED_DATA="$ROOT_DIR/.build/adhoc-release"
TEMP_DIR="$(mktemp -d -t MigMouseAdhocRelease)"
STAGING_DIR="$TEMP_DIR/package"
APP_PATH="$STAGING_DIR/MigMouse.app"
trap 'rm -rf "$TEMP_DIR"' EXIT

echo "Building an ad hoc release without an Apple developer account."
echo "This is NOT notarized; users must approve it in Privacy & Security."

xcodebuild \
  -project "$ROOT_DIR/MigMouse.xcodeproj" \
  -scheme MigMouse \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM= \
  test

xcodebuild \
  -project "$ROOT_DIR/MigMouse.xcodeproj" \
  -scheme MigMouse \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  'ARCHS=arm64 x86_64' \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM= \
  build

mkdir -p "$STAGING_DIR" "$OUTPUT_DIR"
ditto "$DERIVED_DATA/Build/Products/Release/MigMouse.app" "$APP_PATH"
# Package outside file-provider folders to avoid Finder metadata invalidating
# the signature. Sign the freshly built app, never reuse the revoked signature.
xattr -cr "$APP_PATH"
codesign --force --sign - --options runtime --timestamp=none "$APP_PATH"
codesign --verify --deep --strict --all-architectures --verbose=2 "$APP_PATH"
lipo "$APP_PATH/Contents/MacOS/MigMouse" -verify_arch arm64 x86_64
cmp "$ROOT_DIR/LICENSE" "$APP_PATH/Contents/Resources/LICENSE"
cp "$ROOT_DIR/docs/INSTALL-ADHOC.txt" "$STAGING_DIR/INSTALL.txt"

ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$TEMP_DIR/$ZIP_NAME"
# Include the installation instructions beside the app, outside its signature.
(
  cd "$STAGING_DIR"
  /usr/bin/zip -q "$TEMP_DIR/$ZIP_NAME" INSTALL.txt
)

# Verify the actual ZIP contents before replacing any previous local artifact.
ditto -x -k "$TEMP_DIR/$ZIP_NAME" "$TEMP_DIR/check"
codesign --verify --deep --strict --all-architectures --verbose=2 "$TEMP_DIR/check/MigMouse.app"
cmp "$STAGING_DIR/INSTALL.txt" "$TEMP_DIR/check/INSTALL.txt"
cp "$TEMP_DIR/$ZIP_NAME" "$ZIP_PATH"
(
  cd "$OUTPUT_DIR"
  shasum -a 256 "$ZIP_NAME" | tee "$ZIP_NAME.sha256"
)

echo "Ad hoc release artifact: $ZIP_PATH"
echo "Version: v$VERSION ($BUILD); not Developer ID signed or Apple-notarized."
