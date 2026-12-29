#!/bin/bash
# Builds dist/MacGPUZProbe.kext, the optional NVIDIA temperature probe. Does not install or load it.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(<VERSION)
kext="dist/MacGPUZProbe.kext"
sdk=$(xcrun --sdk macosx --show-sdk-path)
target=x86_64-apple-macos26.0

# Apple deprecates IOPCIDevice in favour of PCIDriverKit, which needs an entitlement Apple grants per
# vendor. The class still works on macOS 26, so only that warning is silenced.
rm -rf "$kext"
mkdir -p "$kext/Contents/MacOS" .build
sed "s/>VERSION</>$version</" Kext/Info.plist > "$kext/Contents/Info.plist"
xcrun clang++ -target $target -isysroot "$sdk" -std=gnu++17 -Os -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -Werror \
    -mkernel -fapple-kext -fno-builtin -fno-exceptions -fno-rtti -fno-common \
    -nostdlibinc -isystem "$sdk/System/Library/Frameworks/Kernel.framework/Headers" \
    -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -D__APPLE_API_UNSTABLE -DKEXT_VERSION="\"$version\"" -ISources/CHardware/include \
    -c Kext/MacGPUZProbe.cpp -o .build/MacGPUZProbe.o
xcrun clang++ -target $target -isysroot "$sdk" -nostdlib -Xlinker -kext -lkmodc++ -lkmod -lcc_kext \
    .build/MacGPUZProbe.o -o "$kext/Contents/MacOS/MacGPUZProbe"
codesign --force --sign "${SIGN_IDENTITY:--}" "$kext"
plutil -lint "$kext/Contents/Info.plist"
echo "Built $kext"
