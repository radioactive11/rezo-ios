#!/usr/bin/env bash
# Builds build/ipa/Rezo.ipa, the file people install with SideStore or AltStore. It has no real
# signature: those apps sign it with each person's own Apple account when they install it, so
# no paid Apple account is needed here.
#
#   scripts/build-ipa.sh                        version and build number from the Xcode project
#   VERSION=1.2.0 BUILD=7 scripts/build-ipa.sh  or set them (the release workflow does)
set -euo pipefail
cd "$(dirname "$0")/.."

out=build/ipa
derived=build/DerivedData

settings=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=)
if [[ -n "${VERSION:-}" ]]; then settings+=("MARKETING_VERSION=$VERSION"); fi
if [[ -n "${BUILD:-}" ]]; then settings+=("CURRENT_PROJECT_VERSION=$BUILD"); fi

xcodebuild build -quiet \
  -project Rezo.xcodeproj -scheme Rezo -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$derived" \
  -skipPackagePluginValidation -skipMacroValidation \
  "${settings[@]}"

rm -rf "$out"
mkdir -p "$out/Payload"
cp -R "$derived/Build/Products/Release-iphoneos/Rezo.app" "$out/Payload/"
app="$out/Payload/Rezo.app"

# A stand-in signature (no certificate, no extra permissions). The installer replaces it with a
# real one. Anything bundled inside the app is signed before the app itself.
find "$app" -mindepth 1 -depth \( -name '*.framework' -o -name '*.appex' -o -name '*.dylib' \) \
  -exec codesign --force --sign - --timestamp=none {} \;
codesign --force --sign - --timestamp=none "$app"

(cd "$out" && zip -qry Rezo.ipa Payload)
rm -rf "$out/Payload"
echo "Built $out/Rezo.ipa"
