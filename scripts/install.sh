#!/bin/zsh
# Builds a Release copy of Sundial and installs it in ~/Applications, replacing the old one.
set -euo pipefail
cd "${0:A:h}/.."

xcodegen generate --quiet
xcodebuild -project Sundial.xcodeproj -scheme Sundial -configuration Release \
  -derivedDataPath build -destination 'platform=macOS,arch=arm64' build -quiet

pkill -x Sundial 2>/dev/null || true
mkdir -p ~/Applications
rm -rf ~/Applications/Sundial.app
cp -R build/Build/Products/Release/Sundial.app ~/Applications/
open ~/Applications/Sundial.app
echo "Installed ~/Applications/Sundial.app"
