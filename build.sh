#!/bin/zsh
# Ilovani yig'adi va "My Router.app" yaratadi.
set -e
cd "$(dirname "$0")"
# Universal: Apple Silicon (arm64) + Intel (x86_64)
mkdir -p .build/universal
for ARCH in arm64 x86_64; do
  swift build -c release --triple $ARCH-apple-macosx14.0
  cp .build/out/Products/Release/RouterBoshqaruv .build/universal/RouterBoshqaruv-$ARCH
done
lipo -create .build/universal/RouterBoshqaruv-arm64 .build/universal/RouterBoshqaruv-x86_64 -output .build/universal/RouterBoshqaruv
APP="My Router.app"
rm -rf "$APP" RouterBoshqaruv.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/universal/RouterBoshqaruv "$APP/Contents/MacOS/RouterBoshqaruv"
cp icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>My Router</string>
  <key>CFBundleDisplayName</key><string>My Router</string>
  <key>CFBundleIdentifier</key><string>uz.khasanov.RouterBoshqaruv</string>
  <key>CFBundleExecutable</key><string>RouterBoshqaruv</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundleVersion</key><string>3</string>
  <key>CFBundleURLTypes</key>
  <array><dict><key>CFBundleURLName</key><string>uz.khasanov.RouterBoshqaruv</string>
    <key>CFBundleURLSchemes</key><array><string>myrouter</string></array></dict></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Uydagi routerni boshqarish uchun mahalliy tarmoqqa ulanish kerak.</string>
  <key>NSAppTransportSecurity</key>
  <dict><key>NSAllowsLocalNetworking</key><true/><key>NSAllowsArbitraryLoads</key><true/></dict>
</dict>
</plist>
PLIST
# Widget kengaytmasi (WidgetKit) — Xcode toolchain bilan
XC=/Applications/Xcode.app/Contents/Developer
WX="$APP/Contents/PlugIns/RouterWidget.appex"
mkdir -p "$WX/Contents/MacOS" .build/widget
for ARCH in arm64 x86_64; do
  DEVELOPER_DIR=$XC xcrun swiftc -O -parse-as-library -application-extension \
    -target $ARCH-apple-macos14.0 -sdk "$(DEVELOPER_DIR=$XC xcrun --show-sdk-path)" \
    -module-name RouterWidget \
    Widget/RouterWidgets.swift Sources/RouterBoshqaruv/WidgetSnapshot.swift \
    -framework WidgetKit -framework SwiftUI \
    -Xlinker -e -Xlinker _NSExtensionMain \
    -o .build/widget/RouterWidget-$ARCH
done
lipo -create .build/widget/RouterWidget-arm64 .build/widget/RouterWidget-x86_64 -output "$WX/Contents/MacOS/RouterWidget"
cp Widget/Info.plist "$WX/Contents/Info.plist"
codesign --force --sign - --entitlements Widget/Widget.entitlements "$WX"
codesign --force --sign - "$APP"
touch "$APP"
echo "Tayyor: $(pwd)/$APP"
