#!/bin/bash

# Folderium DMG Build Script
# This script builds the app and creates a distributable DMG file

set -e

# Configuration
APP_NAME="Folderium"
APP_BUNDLE_ID="com.folderium.app"
VERSION="1.0.0"
BUILD_DIR="build"
ARCHIVE_APP="$BUILD_DIR/Folderium.xcarchive/Products/Applications/${APP_NAME}.app"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"
DMG_TEMP_DIR="/tmp/folderium_dmg_temp"
STAGED_APP="$DMG_TEMP_DIR/${APP_NAME}.app"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Prevent cp from copying Finder/iCloud extended attributes into the DMG.
export COPYFILE_DISABLE=1

resolve_sign_identity() {
    if [ -n "${CODESIGN_IDENTITY:-}" ]; then
        echo "$CODESIGN_IDENTITY"
        return
    fi

    security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/Developer ID Application/ { print $2; exit }'
}

echo -e "${GREEN}🚀 Building Folderium DMG...${NC}"

# Clean previous builds
echo -e "${YELLOW}🧹 Cleaning previous builds...${NC}"
rm -rf "$BUILD_DIR"
rm -rf "$DMG_TEMP_DIR"
rm -f "$DMG_NAME"

# Strip extended attributes from sources (avoids codesign "detritus" failures on iCloud/Desktop paths)
echo -e "${YELLOW}🧽 Stripping extended attributes from sources...${NC}"
xattr -cr Folderium 2>/dev/null || true

mkdir -p "$BUILD_DIR"
mkdir -p "$DMG_TEMP_DIR"

# Archive without signing; signing happens after xattr cleanup on the built .app
echo -e "${YELLOW}🔨 Building Xcode project...${NC}"
/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild -project Folderium.xcodeproj \
    -scheme Folderium \
    -configuration Release \
    -derivedDataPath "$BUILD_DIR" \
    -archivePath "$BUILD_DIR/Folderium.xcarchive" \
    CODE_SIGNING_ALLOWED=NO \
    OTHER_SWIFT_FLAGS="-disable-sandbox" \
    archive

echo -e "${YELLOW}📦 Preparing app bundle...${NC}"
ditto --norsrc --noextattr "$ARCHIVE_APP" "$STAGED_APP"
xattr -cr "$STAGED_APP" 2>/dev/null || true

SIGN_IDENTITY="$(resolve_sign_identity)"
if [ -n "$SIGN_IDENTITY" ]; then
    echo -e "${YELLOW}🔐 Signing app bundle (${SIGN_IDENTITY})...${NC}"
    codesign --force --deep --sign "$SIGN_IDENTITY" \
        --entitlements Folderium/Folderium.entitlements \
        "$STAGED_APP" \
        || echo -e "${RED}⚠️  App signing failed; continuing with ad-hoc signed build${NC}"
else
    echo -e "${YELLOW}🔐 Ad-hoc signing app bundle with Folderium.entitlements (App Sandbox)...${NC}"
    codesign --force --deep --sign - \
        --entitlements Folderium/Folderium.entitlements \
        "$STAGED_APP"
fi

ln -s /Applications "$DMG_TEMP_DIR/Applications"

echo -e "${YELLOW}💿 Creating DMG...${NC}"
hdiutil create -volname "$APP_NAME" \
    -srcfolder "$DMG_TEMP_DIR" \
    -ov -format UDZO \
    "$DMG_NAME"

echo -e "${YELLOW}🧹 Cleaning up...${NC}"
rm -rf "$DMG_TEMP_DIR"

if [ -n "$SIGN_IDENTITY" ]; then
    echo -e "${YELLOW}🔐 Signing DMG...${NC}"
    codesign --force --sign "$SIGN_IDENTITY" "$DMG_NAME" \
        || echo -e "${RED}⚠️  DMG signing failed (optional)${NC}"
fi

echo -e "${YELLOW}✅ Verifying DMG...${NC}"
hdiutil verify "$DMG_NAME"

echo -e "${GREEN}🎉 DMG created successfully: $DMG_NAME${NC}"
echo -e "${GREEN}📊 DMG size: $(du -h "$DMG_NAME" | cut -f1)${NC}"

WEBSITE_DMG_LINK="../website/$DMG_NAME"
rm -f "$WEBSITE_DMG_LINK"
ln -sf "../MacOS App/$DMG_NAME" "$WEBSITE_DMG_LINK"
echo -e "${GREEN}🔗 Website download link updated: $WEBSITE_DMG_LINK${NC}"

open -R "$DMG_NAME"
