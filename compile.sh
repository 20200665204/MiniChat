#!/bin/bash
# Build both chat surfaces against the exact version of the shipped GeckoView.
set -euo pipefail
root="$PWD"
mkdir -p build
cd build
tag=$(gh release view -R minh-ton/reynard-browser --json tagName -q .tagName)
[[ "$tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
echo "$tag" > engine-tag
gh release download "$tag" -R minh-ton/reynard-browser -p Reynard-TrollStore.tipa
digest=$(gh release view "$tag" -R minh-ton/reynard-browser --json assets -q '.assets[] | select(.name=="Reynard-TrollStore.tipa").digest')
[[ "sha256:$(shasum -a 256 Reynard-TrollStore.tipa | cut -d' ' -f1)" == "$digest" ]]
git clone --depth 1 -b "$tag" https://github.com/minh-ton/reynard-browser.git base
ff=$(git -C base ls-tree HEAD engine/firefox | awk '{print $3}')
[[ "$ff" =~ ^[0-9a-f]{40}$ ]]
git -C base rev-parse HEAD > base-commit
echo "$ff" > firefox-commit
unzip -q Reynard-TrollStore.tipa 'Payload/Reynard.app/Frameworks/GeckoView.framework/*'
frameworks="$PWD/Payload/Reynard.app/Frameworks"
gv="$frameworks/GeckoView.framework"
python3 "$root/containers.py" "$gv"
codesign --force --sign - --preserve-metadata=identifier "$gv"
codesign --verify --strict "$gv"
mkdir -p context
cp "$gv/GeckoView" "$gv/_CodeSignature/CodeResources" "$gv/Frameworks/chrome/geckoview/content/geckoview.js" "$gv/Frameworks/actors/GeckoViewContentChild.sys.mjs" context/
mkdir -p "$gv/Headers" "$gv/Modules/GeckoView.swiftmodule"
for file in widget/uikit/GeckoViewSwiftSupport.h toolkit/xre/IOSBootstrap.h widget/uikit/GeckoViewRuntimeSupport.h; do
  mkdir -p "$(dirname "$file")"
  if ! grep -q '^new file' "base/patches/$file.patch"; then
    curl -fsSL --retry 3 "https://raw.githubusercontent.com/mozilla-firefox/firefox/$ff/$file" -o "$file"
  fi
  patch -p1 < "base/patches/$file.patch"
  cp "$file" "$gv/Headers/"
done
cp base/browser/{GeckoView/Runtime/GeckoRuntimeBridge.h,GeckoView/Support/WebRequestErrorBridge.h,Helper/ExtensionBridge.h} "$gv/Headers/"
sed '/TSUtils.h/d' base/browser/GeckoView/View/GeckoView.h > "$gv/Headers/GeckoView.h"
echo 'framework module GeckoView { umbrella header "GeckoView.h" export * module * { export * } }' > "$gv/Modules/module.modulemap"
xcodebuild -version
xcrun swiftc "$root"/Client/{GPTNavigationPolicy,GPTUserAgentPolicy,ChatLayout,ChatRoutes,MiniPreferences}.swift "$root"/Tests/{LayoutTests,main}.swift -o test-navigation
./test-navigation
FLAGS=(-sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -swift-version 5 -F "$frameworks" -target arm64-apple-ios13.0)
xcrun swiftc "${FLAGS[@]}" -parse-as-library -module-name GeckoView -import-underlying-module -emit-module -emit-module-path "$gv/Modules/GeckoView.swiftmodule/arm64-apple-ios.swiftmodule" $(find base/browser/GeckoView -name '*.swift') >module.log 2>&1 || { grep -A5 'error:' module.log | head -120; exit 1; }
xcrun swiftc "${FLAGS[@]}" -target arm64-apple-ios15.0 -module-name MiniChatUI -emit-library -O -framework GeckoView -Xlinker -install_name -Xlinker '@executable_path/Frameworks/MiniChat.dylib' "$root"/Client/*.swift -o MiniChat.dylib >client.log 2>&1 || { grep -A6 -E 'error:|Undefined symbols|not found|referenced from' client.log | head -150; tail -16 client.log; exit 1; }
otool -L MiniChat.dylib

