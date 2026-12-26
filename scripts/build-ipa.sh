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

# A stand-in signature (no certificate). The installer replaces it with a real one. Anything bundled
# inside the app is signed before the app itself.
find "$app" -mindepth 1 -depth \( -name '*.framework' -o -name '*.dylib' \) \
  -exec codesign --force --sign - --timestamp=none {} \;

# The app and its widgets ask for one permission: the storage they share (an App Group). The
# installer reads it from this signature, and sets the group up on the person's own account.
group=$(plutil -extract RezoAppGroup raw "$app/Info.plist")
permissions="$out/permissions.plist"
plutil -create xml1 "$permissions"
plutil -insert 'com\.apple\.security\.application-groups' -json "[\"$group\"]" "$permissions"
for part in "$app"/PlugIns/*.appex "$app"; do
  codesign --force --sign - --timestamp=none --entitlements "$permissions" "$part"
done
rm "$permissions"

(cd "$out" && zip -qry Rezo.ipa Payload)
rm -rf "$out/Payload"
echo "Built $out/Rezo.ipa"
