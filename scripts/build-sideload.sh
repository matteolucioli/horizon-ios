#!/usr/bin/env bash
set -euo pipefail

xcodebuild -project HorizonNav.xcodeproj -scheme HorizonNav -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/device \
  -clonedSourcePackagesDirPath build/packages \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_ENTITLEMENTS= build

app="$PWD/build/device/Build/Products/Release-iphoneos/HorizonNav.app"
ipa="$PWD/build/HorizonNav-AndroidStyle-unsigned.ipa"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
payload="$stage/Payload/HorizonNav.app"
ditto "$app" "$payload"
cp LICENSE "$payload/LICENSE.txt"
test -s "$payload/HorizonVehicle.glb"
plist="$payload/Info.plist"
/usr/libexec/PlistBuddy -c 'Delete :UIApplicationSceneManifest:UISceneConfigurations:CPTemplateApplicationSceneSessionRoleApplication' "$plist"
/usr/libexec/PlistBuddy -c 'Delete :UIApplicationSceneManifest:UISceneConfigurations:CPTemplateApplicationInstrumentClusterSceneSessionRoleApplication' "$plist"
/usr/libexec/PlistBuddy -c 'Delete :CPSupportsInstrumentClusterNavigationScene' "$plist"
binary="$payload/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist")"
test -s "$binary"
test ! -e "$payload/embedded.mobileprovision"
test ! -d "$payload/_CodeSignature"
xcrun lipo "$binary" -verify_arch arm64
xcrun vtool -show-build "$binary" | tee /dev/stderr | awk '$1 == "platform" && toupper($2) == "IOS" { ok = 1 } END { exit !ok }'
# The Live Activity extension: embedded, unsigned, a WidgetKit extension whose bundle id and version follow the app's.
test "$(/usr/libexec/PlistBuddy -c 'Print :NSSupportsLiveActivities' "$plist")" = true
appex="$payload/PlugIns/HorizonTransitActivity.appex"
appex_plist="$appex/Info.plist"
test "$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$appex_plist")" = com.apple.widgetkit-extension
app_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")
appex_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$appex_plist")
test "${appex_id#"$app_id".}" != "$appex_id"
for key in CFBundleShortVersionString CFBundleVersion; do
  test "$(/usr/libexec/PlistBuddy -c "Print :$key" "$appex_plist")" = "$(/usr/libexec/PlistBuddy -c "Print :$key" "$plist")"
done
appex_binary="$appex/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$appex_plist")"
test -s "$appex_binary"
test ! -e "$appex/embedded.mobileprovision"
test ! -d "$appex/_CodeSignature"
xcrun lipo "$appex_binary" -verify_arch arm64
rm -f "$ipa"
(cd "$stage" && zip -qry "$ipa" Payload)
unzip -tq "$ipa"
unzip -Z1 "$ipa" | awk '$0 == "Payload/HorizonNav.app/Info.plist" { ok = 1 } END { exit !ok }'
unzip -Z1 "$ipa" | awk '$0 == "Payload/HorizonNav.app/PlugIns/HorizonTransitActivity.appex/Info.plist" { ok = 1 } END { exit !ok }'
shasum -a 256 "$ipa"
