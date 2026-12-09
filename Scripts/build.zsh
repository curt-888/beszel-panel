#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
app="$PWD/Build/Ubuntu Panel.app"
widget="$app/Contents/PlugIns/PanelWidget.appex"
handler="$app/Contents/PlugIns/DeviceOptions.appex"
for bundle in "$app" "$widget" "$handler"; do
    mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
    cp Resources/PanelDevice.intentdefinition "$bundle/Contents/Resources/"
done
cp Resources/AppInfo.plist "$app/Contents/Info.plist"
cp Resources/WidgetInfo.plist "$widget/Contents/Info.plist"
cp Resources/DeviceOptionsInfo.plist "$handler/Contents/Info.plist"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
opts=(-parse-as-library -swift-version 5 -O -sdk "$sdk")
ext=(-application-extension -Xlinker -e -Xlinker _NSExtensionMain)
xcrun swift Scripts/icon.swift Build/Panel.iconset
iconutil -c icns Build/Panel.iconset -o "$app/Contents/Resources/Panel.icns"
for arch in arm64 x86_64; do
    dest="$PWD/Build/$arch"
    mkdir -p "$dest"
    target=(-target "${arch}-apple-macosx14.0")
    xcrun swiftc "${opts[@]}" "${target[@]}" "${ext[@]}" Sources/Shared/*.swift Sources/Intents/DeviceIntent.swift Sources/Widget/*.swift -o "$dest/PanelWidget"
    xcrun swiftc "${opts[@]}" "${target[@]}" "${ext[@]}" Sources/Shared/Models.swift Sources/Intents/*.swift -o "$dest/DeviceOptions"
    xcrun swiftc "${opts[@]}" "${target[@]}" Sources/Shared/*.swift Sources/App/*.swift -o "$dest/Ubuntu Panel"
done
identity="${PANEL_SIGN_IDENTITY:--}"
for bundle in "$widget" "$handler" "$app"; do
    exe="$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$bundle/Contents/Info.plist")"
    xcrun lipo -create "Build/arm64/$exe" "Build/x86_64/$exe" -output "$bundle/Contents/MacOS/$exe"
    entitlements=Resources/Widget.entitlements
    if [[ "$bundle" == "$app" ]]; then entitlements=Resources/App.entitlements; fi
    codesign --force --sign "$identity" --entitlements "$entitlements" "$bundle"
done
codesign --verify --deep --strict "$app"
echo "已构建：$app"
