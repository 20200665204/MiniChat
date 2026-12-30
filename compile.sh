#!/bin/bash
# Build both chat surfaces against the exact version of the shipped GeckoView.
set -euo pipefail
root="$PWD"
mkdir -p build
cd build
cache_dir="$PWD/engine-cache"
mkdir -p "$cache_dir"

tag=$(gh release view -R minh-ton/reynard-browser --json tagName -q .tagName)
[[ "$tag" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
echo "$tag" > engine-tag
digest=$(gh release view "$tag" -R minh-ton/reynard-browser --json assets -q '.assets[] | select(.name=="Reynard-TrollStore.tipa").digest')

cache_hit=false
if [[ -f "$cache_dir/engine-tag" ]] && [[ "$(cat "$cache_dir/engine-tag")" == "$tag" ]] &&
   [[ -f "$cache_dir/Reynard-TrollStore.tipa" ]] &&
   [[ "sha256:$(shasum -a 256 "$cache_dir/Reynard-TrollStore.tipa" | cut -d' ' -f1)" == "$digest" ]] &&
   [[ -f "$cache_dir/base-commit" ]] && [[ -f "$cache_dir/firefox-commit" ]] &&
   [[ -d "$cache_dir/Headers" ]] &&
   [[ -f "$cache_dir/GeckoView.swiftmodule/arm64-apple-ios.swiftmodule" ]] &&
   [[ -f "$cache_dir/module.modulemap" ]]; then
  cache_hit=true
  echo "Using cached GeckoView engine artifacts for Reynard $tag"
  cp "$cache_dir/Reynard-TrollStore.tipa" Reynard-TrollStore.tipa
  cp "$cache_dir/base-commit" base-commit
  cp "$cache_dir/firefox-commit" firefox-commit
else
  echo "Preparing fresh GeckoView engine artifacts for Reynard $tag"
  gh release download "$tag" -R minh-ton/reynard-browser -p Reynard-TrollStore.tipa --clobber
  [[ "sha256:$(shasum -a 256 Reynard-TrollStore.tipa | cut -d' ' -f1)" == "$digest" ]]
  rm -rf base
  git clone --depth 1 -b "$tag" https://github.com/minh-ton/reynard-browser.git base
  ff=$(git -C base ls-tree HEAD engine/firefox | awk '{print $3}')
  [[ "$ff" =~ ^[0-9a-f]{40}$ ]]
  git -C base rev-parse HEAD > base-commit
  echo "$ff" > firefox-commit
fi

# Always patch and sign a clean upstream GeckoView.framework before attaching Headers/Modules.
rm -rf Payload context
unzip -q Reynard-TrollStore.tipa 'Payload/Reynard.app/Frameworks/GeckoView.framework/*'
frameworks="$PWD/Payload/Reynard.app/Frameworks"
gv="$frameworks/GeckoView.framework"
python3 "$root/containers.py" "$gv"
codesign --force --sign - --preserve-metadata=identifier "$gv"
codesign --verify --strict "$gv"
mkdir -p context
cp "$gv/GeckoView" "$gv/_CodeSignature/CodeResources" "$gv/Frameworks/chrome/geckoview/content/geckoview.js" "$gv/Frameworks/actors/GeckoViewContentChild.sys.mjs" context/

mkdir -p "$gv/Headers" "$gv/Modules/GeckoView.swiftmodule"
xcodebuild -version
FLAGS=(-sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -swift-version 5 -F "$frameworks" -target arm64-apple-ios13.0)

if [[ "$cache_hit" == "true" ]]; then
  cp -R "$cache_dir/Headers/." "$gv/Headers/"
  cp -R "$cache_dir/GeckoView.swiftmodule/." "$gv/Modules/GeckoView.swiftmodule/"
  cp "$cache_dir/module.modulemap" "$gv/Modules/module.modulemap"
else
  ff=$(cat firefox-commit)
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
  xcrun swiftc "${FLAGS[@]}" -parse-as-library -module-name GeckoView -import-underlying-module -emit-module -emit-module-path "$gv/Modules/GeckoView.swiftmodule/arm64-apple-ios.swiftmodule" $(find base/browser/GeckoView -name '*.swift') >module.log 2>&1 || { grep -A5 'error:' module.log | head -120; exit 1; }

  rm -rf "$cache_dir/Headers" "$cache_dir/GeckoView.swiftmodule"
  mkdir -p "$cache_dir/Headers" "$cache_dir/GeckoView.swiftmodule"
  cp Reynard-TrollStore.tipa "$cache_dir/Reynard-TrollStore.tipa"
  cp engine-tag "$cache_dir/engine-tag"
  cp base-commit "$cache_dir/base-commit"
  cp firefox-commit "$cache_dir/firefox-commit"
  cp -R "$gv/Headers/." "$cache_dir/Headers/"
  cp -R "$gv/Modules/GeckoView.swiftmodule/." "$cache_dir/GeckoView.swiftmodule/"
  cp "$gv/Modules/module.modulemap" "$cache_dir/module.modulemap"
fi

xcrun swiftc "$root"/Client/{GPTNavigationPolicy,GPTUserAgentPolicy,ChatLayout,ChatRoutes,MiniPreferences}.swift "$root"/Tests/{LayoutTests,main}.swift -o test-navigation
./test-navigation
xcrun swiftc "${FLAGS[@]}" -target arm64-apple-ios15.0 -module-name MiniChatUI -emit-library -O -framework GeckoView -Xlinker -install_name -Xlinker '@executable_path/Frameworks/MiniChat.dylib' "$root"/Client/*.swift -o MiniChat.dylib >client.log 2>&1 || { grep -A6 -E 'error:|Undefined symbols|not found|referenced from' client.log | head -150; tail -16 client.log; exit 1; }
otool -L MiniChat.dylib
