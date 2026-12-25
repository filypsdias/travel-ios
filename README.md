# Tripola for iPhone

The native SwiftUI app for Tripola, the family trip planner. It targets iOS 26 and uses Liquid Glass. It talks to the Tripola server (`AppModel.defaultServer`, https://tripola.app).

Trips, days on a map, bookings, boarding passes, documents, budget, shopping and photos, readable without a connection. The share menu
is left out unless the project is generated with `SHARE_MENU=YES xcodegen generate`.

`App/` is the app, `Packages/TravelKit` everything that needs no screen (it also builds on Linux), and `project.yml` makes the Xcode project.

## Run it on your iPhone (free Apple ID, no paid account)

1. **On the Mac,** install the tools: Xcode 26 or later, then XcodeGen with `brew install xcodegen`.
2. **Get the code** and open the project:
   ```sh
   git clone https://github.com/filypsdias/travel-ios.git
   cd travel-ios
   xcodegen generate
   open Travel.xcodeproj
   ```
3. **Set up signing.** In Xcode, open **Settings → Accounts**, add your Apple ID and wait until it shows "Personal Team".
4. **Pick the team.** Select the **Travel** target (the Xcode project, target and bundle ID keep the internal name `travel`), open **Signing & Capabilities** and choose your Personal Team as the Team.
   - If Xcode says the bundle ID is taken, change `com.filypsdias.tripola` to something unique, e.g. `com.yourname.travel`.
5. **Connect the iPhone** with a cable and unlock it. Tap **Trust** on the phone.
6. **Turn on Developer Mode.** On the iPhone, open **Settings → Privacy & Security → Developer Mode**, turn it on and restart the phone.
7. **Run it.** In Xcode, pick your iPhone as the run destination and press **Run** (⌘R).
8. **Trust yourself as the developer.** The first launch is blocked. On the iPhone, open **Settings → General → VPN & Device Management**, tap your Apple ID and choose **Trust**. Then open Tripola again.
9. **Connect the app to your account.**
   1. On the Tripola website, open **Account → iPhone app → Connect iPhone**.
   2. Type the 8-character code into the app.
   3. The code works once and expires after 10 minutes.
   4. You can remove the phone from the same page later.

**Limits of a free Apple ID:**
- The app stops opening after 7 days. Plug the phone in and press Run again; your data stays.
- You can have up to 3 such apps on a device.

## Develop

```sh
scripts/check.sh     # everything that can be checked without a Mac
cd Packages/TravelKit && TRAVEL_SERVER=https://… TRAVEL_TOKEN=tr_… swift test --filter testLiveServerDecodes   # check the real server's JSON still decodes
```

To run the app with a made-up trip and no server, add `-demo` to the launch arguments.
