#!/bin/bash
# Local, ad-hoc signed Apple Silicon distribution. No developer credentials required.
set -euo pipefail
cd "$(dirname "$0")/.."
artifact_dir="$PWD/outputs"
mkdir -p "$artifact_dir" build
stage="$(mktemp -d "$PWD/build/release-stage.XXXXXX")"
derived="$PWD/build/release"
xcodebuild build -scheme Promptly -configuration Release -destination 'platform=macOS,arch=arm64' \
    -jobs 4 -derivedDataPath "$derived" ONLY_ACTIVE_ARCH=YES ARCHS=arm64 \
    CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
    'OTHER_SWIFT_FLAGS=$(inherited) -file-prefix-map "$(SRCROOT)"=. -debug-prefix-map "$(SRCROOT)"=.' \
    > "$stage/build.log" 2>&1 || { tail -n 40 "$stage/build.log" >&2; exit 1; }

source_app="$derived/Build/Products/Release/Promptly.app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$source_app/Contents/Info.plist")"
app="$stage/PromptShelf.app"
ditto --norsrc --noextattr "$source_app" "$app"
# Release builds still carry linker references to local object files.
# Discard those before applying the final local signature.
xcrun strip -S -x "$app/Contents/MacOS/Promptly"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
test "$(lipo -archs "$app/Contents/MacOS/Promptly")" = arm64
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" = studio.qiushan.PromptShelf
for resource in PromptShelf-Workspace.html OPEN_SOURCE_NOTICES.txt WORKSPACE_NOTICES.txt; do
    cmp "Promptly/Resources/$resource" "$app/Contents/Resources/$resource"
done
python3 scripts/check-package.py "$app"
zip="PromptShelf-$version-macos-arm64.zip"
dmg="PromptShelf-$version-macos-arm64.dmg"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$stage/$zip"
unzip -tq "$stage/$zip"
mkdir "$stage/volume"
ditto --norsrc --noextattr "$app" "$stage/volume/PromptShelf.app"
ln -s /Applications "$stage/volume/Applications"
hdiutil create -quiet -volname 'PromptShelf' -srcfolder "$stage/volume" -format UDZO -fs HFS+ "$stage/$dmg"
hdiutil verify -quiet "$stage/$dmg"
cp examples/Starter.json "$stage/Starter.json"
cp examples/Starter.en.json "$stage/Starter.en.json"
(cd "$stage" && shasum -a 256 "$dmg" "$zip" Starter.json Starter.en.json > SHA256SUMS.txt)
cp "$stage/$dmg" "$stage/$zip" "$stage/Starter.json" "$stage/Starter.en.json" "$stage/SHA256SUMS.txt" "$artifact_dir/"
(cd "$artifact_dir" && shasum -a 256 -c SHA256SUMS.txt)
printf 'Built %s\nArchives in %s\n' "$app" "$artifact_dir"
