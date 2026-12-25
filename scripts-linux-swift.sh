#!/bin/sh
# Runs Swift on TravelKit, the part of the app that builds without a Mac: ./scripts-linux-swift.sh build, or test.
# Where there is no root to install Swift, it is unpacked in ~/.local/swift, with the gcc files it needs. SwiftPM can't hand
# clang --gcc-toolchain, so CCC_OVERRIDE_OPTIONS does; its # keeps clang from printing a line about that for every file.
if [ -d "$HOME/.local/swift" ]; then
    export PATH="$HOME/.local/swift/bin:$HOME/.local/swift/swift-6.1.2-RELEASE-ubuntu24.04/usr/bin:$PATH"
    export CCC_OVERRIDE_OPTIONS="#+--gcc-toolchain=$HOME/.local/swift/gcc/root/usr"
fi
cd "$(dirname "$0")/Packages/TravelKit" && exec swift "$@"
