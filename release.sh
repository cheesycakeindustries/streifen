#!/bin/zsh
# Baut die App und packt sie als ZIP für einen GitHub-Release. Aufruf: ./release.sh 1.0
set -e
cd "$(dirname "$0")"
VERSION="${1:-1.0}"
VERSION="$VERSION" ./build.sh
mkdir -p dist
ZIP="dist/Streifen-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "Streifen.app" "$ZIP"
cp "$ZIP" dist/Streifen.zip
shasum -a 256 "$ZIP"
echo "Fertig: $ZIP (+ dist/Streifen.zip)"
