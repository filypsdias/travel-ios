---
name: testflight
description: Upload a Tripola build to TestFlight from main and check that Apple accepted it.
disable-model-invocation: true
---

# Send a build to TestFlight

Testers get the build, so only do this when the person asked for it.

1. Check that the change is merged and that iOS CI passed on `main` (`gh run list --branch main -L 5`).
2. Check that the server routes it needs are live.
3. Start it: `gh workflow run testflight.yml --ref main`. It takes 5 to 10 minutes. The build number is 100 plus the run
   number.
4. Check once with `gh run list --workflow testflight.yml -L 1`. If it's still running, give the link instead of waiting.
5. A green run means uploaded, not available: Apple still processes the build. Report it as uploaded until App Store
   Connect shows it as valid.

Adding the build to external testers, or submitting it for review, is a separate request. If signing fails, report the
error line only. Don't print certificates, keys or profiles: these logs are public.
