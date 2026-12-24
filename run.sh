#!/bin/bash
set -e

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
XCODEBUILD="/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild"
PROJECT="$PROJECT_DIR/Online Indicator.xcodeproj"
SCHEME="Online Indicator"
DERIVED_DATA="$HOME/Library/Developer/Xcode/DerivedData/Online_Indicator-ajbujxrjwilwyjbeovqzqkgnsnbe/Build/Products/Debug"
APP="$DERIVED_DATA/Online Indicator.app"

echo "Building..."
$XCODEBUILD -project "$PROJECT" -scheme "$SCHEME" -configuration Debug build

echo "Quitting existing instance..."
killall "Online Indicator" 2>/dev/null || true
sleep 1

echo "Launching..."
open "$APP"
echo "Done."
