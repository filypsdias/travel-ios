#!/bin/sh
# Sends main to TestFlight. Testers get the build, so use --yes only when the owner asked for one.
#
#   scripts/testflight.sh                 is main ready, what is new in it, and what would run
#   scripts/testflight.sh --yes           the same, and then it runs
#   scripts/testflight.sh --no-upload     only archives, to see whether signing works
#   scripts/testflight.sh --share-menu    puts Tripola in the share menu
set -eu
cd "$(dirname "$0")/.."

yes="" inputs=""
for option in "$@"; do
    case $option in
        --yes) yes=1 ;;
        --no-upload) inputs="$inputs -f upload=false" ;;
        --share-menu) inputs="$inputs -f share_menu=true" ;;
        *) echo "There is no option $option."; sed -n '4,7s/^# *//p' "$0"; exit 2 ;;
    esac
done
command="gh workflow run testflight.yml --ref main$inputs"

main=$(gh api 'repos/{owner}/{repo}/commits/main' -q .sha)
ci=$(gh run list --workflow ios.yml --branch main --commit "$main" -L 1 --json status,conclusion,url \
    -q '.[] | "\(.status) \(.conclusion) \(.url)"')
case $ci in
    "completed success "*) echo "main is $main, and CI passed on it." ;;
    *) echo "Not ready. CI has to pass on main first. For $main it says: ${ci:-nothing yet}"; exit 1 ;;
esac

# The build number is 100 + the number of the run (testflight.yml).
last=$(gh run list --workflow testflight.yml --event workflow_dispatch --status success -L 1 --json headSha,number \
    -q '.[] | "\(.headSha) \(100 + .number)"')
if [ -n "$last" ]; then
    compare="repos/{owner}/{repo}/compare/${last% *}...$main"
    echo "New since build ${last#* }. If a change is missing here, it isn't merged:"
    gh api "$compare" -q '.commits[] | select(.parents | length < 2) | "  " + (.commit.message | split("\n")[0])'
    echo "Server calls that are new since then. The live server has to answer each of them already:"
    gh api "$compare" -q 'def calls($sign): [.patch | split("\n")[] | select(startswith($sign)) | scan("\"(/api/[^\"]*)")[0]];
        .files[]? | select(.filename | endswith("/LiveService.swift")) | calls("+") - calls("-") | unique[] | "  " + .'
fi

if [ -z "$yes" ]; then
    echo "Nothing was started. With --yes this runs: $command"
    exit
fi
$command
sleep 5
gh run list --workflow testflight.yml --event workflow_dispatch -L 1 --json number,url -q '.[] | "Build \(100 + .number): \(.url)"'
cat <<'END'
It takes 5 to 10 minutes. Look once, and give the link instead of waiting for it.
Green means that Apple has the build, not that testers do: say "uploaded" until App Store Connect shows it as valid.
External testers and App Store review are separate requests, and need their own yes.
If signing fails, pass on the error line only, never a certificate, a key or a profile: these logs are public.
END
