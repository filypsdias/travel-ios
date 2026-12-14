#!/bin/sh
# Build and test TravelKit on the Linux VPS (Swift 6.1 toolchain in ~/.local/swift, no root needed).
export PATH="$HOME/.local/swift/bin:$HOME/.local/swift/swift-6.1.2-RELEASE-ubuntu24.04/usr/bin:$PATH"
export CCC_OVERRIDE_OPTIONS="+--gcc-toolchain=$HOME/.local/swift/gcc/root/usr"
cd "$(dirname "$0")/Packages/TravelKit" && exec swift "$@" 2>&1 | grep -v "CCC_OVERRIDE_OPTIONS"
