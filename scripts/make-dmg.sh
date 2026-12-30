#!/bin/zsh
# Builds the app for everyone else and puts it in a DMG, in build/. It's signed without a developer account, so macOS asks
# people to allow it the first time.
set -euo pipefail
cd "${0:A:h}/.."

derived=build/release
app="$derived/Build/Products/Release/Juneth Flashcard.app"

# Made again, as the one from last time has lost the entitlement that's taken out below.
rm -rf "$app"
xcodebuild -quiet -project JunethFlashcard.xcodeproj -scheme JunethFlashcard -configuration Release \
    -derivedDataPath $derived -destination 'generic/platform=macOS' build

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT

# The debug symbols name folders on this Mac.
strip -S "$app/Contents/MacOS/Juneth Flashcard" 2>/dev/null

# Signed again without the entitlement that lets a debugger into the app. Leaving out Xcode's base entitlements would take
# the sandbox away too, and then the app would look for its library somewhere else.
codesign -d --entitlements - --xml "$app" 2>/dev/null > "$staging/entitlements.plist"
plutil -remove 'com\.apple\.security\.get-task-allow' "$staging/entitlements.plist"
codesign --force --sign - --options runtime --entitlements "$staging/entitlements.plist" "$app"
rm "$staging/entitlements.plist"

codesign --verify --deep --strict "$app"
entitlements=$(codesign -d --entitlements - "$app" 2>/dev/null)
[[ $entitlements == *app-sandbox* ]] || { echo "The app isn't sandboxed." >&2; exit 1 }
[[ $entitlements != *get-task-allow* ]] || { echo "The app can still be debugged." >&2; exit 1 }

! grep -qa "$HOME" "$app/Contents/MacOS/Juneth Flashcard" || { echo "The app names a folder on this Mac." >&2; exit 1 }

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dmg="build/Juneth-Flashcard-$version.dmg"
ditto "$app" "$staging/Juneth Flashcard.app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -ov -volname "Juneth Flashcard" -srcfolder "$staging" -format UDZO "$dmg"

echo "$dmg"
shasum -a 256 "$dmg"
