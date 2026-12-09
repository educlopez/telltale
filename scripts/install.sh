#!/bin/zsh
# Builds a Release copy of Telltale and installs it in ~/Applications, replacing the old one.
set -euo pipefail
cd "${0:A:h}/.."

xcodegen generate --quiet
xcodebuild -project Telltale.xcodeproj -scheme Telltale -configuration Release \
  -derivedDataPath build -destination 'platform=macOS,arch=arm64' build -quiet

pkill -x Telltale 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/Telltale.app
cp -R build/Build/Products/Release/Telltale.app ~/Applications/
open ~/Applications/Telltale.app
echo "Installed ~/Applications/Telltale.app"
