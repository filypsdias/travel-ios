#!/bin/sh
# Everything that can be checked without a Mac. CI runs the same (the core-linux job in .github/workflows/ios.yml).
# One part that fails doesn't stop the others, so one run shows everything there is to fix.
cd "$(dirname "$0")/.." || exit 1
failed=""
python3 scripts/check.py || failed="$failed scripts/check.py"
python3 scripts/check-privacy-manifest.py || failed="$failed scripts/check-privacy-manifest.py"
./scripts-linux-swift.sh test --parallel || failed="$failed swift test"
[ -z "$failed" ] && echo "scripts/check.sh: all passed" && exit 0
echo "scripts/check.sh: failed:$failed (see above)"
exit 1
