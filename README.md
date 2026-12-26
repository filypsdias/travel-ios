# Tripola for iPhone

The native SwiftUI app for Tripola, the family trip planner. It targets iOS 26 and uses Liquid Glass. It talks to the Tripola server (`AppModel.defaultServer`, https://tripola.app).

**What it does:**
- Lists your trips.
- **Today:** the photo hero and a countdown.
- **Days:** a map with the route and directions, and the day's own checklist.
- **Bookings:** flights, stays and the car.
- **Docs:** boarding passes, with the codes redrawn on the phone, plus each traveller's documents and files.
- **More:**
  - checklist and packing, with reminders on the phone, and quantities worked out for a child, and packing sorted by kind;
  - budget in any currency;
  - shopping;
  - photos;
  - people;
  - notes;
  - Ask AI, where suggestions wait for your Apply;
  - AI settings.
- **Share menu:** share an Instagram, TikTok or other post to Tripola, check the places and the trip, and add them as ideas. Off for now: a build has it only when the project is generated with `SHARE_MENU=YES xcodegen generate`, and the server's `shared_posts` switch must be on.
- **Offline:** everything you've opened stays readable without a connection.

## Layout

| Path | What |
|---|---|
| `Packages/TravelKit` | Models, the server client, the offline cache, formatting and the demo trip. Plain Swift; it also builds and tests on Linux. |
| `App/Sources` | The SwiftUI app. |
| `UITests` | A demo walkthrough that saves a screenshot per screen. |
| `project.yml` | The XcodeGen spec. `Travel.xcodeproj` is generated from it. |
| `share-menu.yml` | The share menu extension, added to the spec with `SHARE_MENU=YES`. CI builds and tests it; TestFlight leaves it out unless `share_menu` is ticked. |
| `.github/workflows/ios.yml` | CI on GitHub's macOS runners: it builds the app, runs the tests and records the walkthrough on an iPhone simulator. |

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
cd Packages/TravelKit && swift test            # core tests (macOS or Linux)
TRAVEL_SERVER=https://… TRAVEL_TOKEN=tr_… swift test --filter testLiveServerDecodes   # check the real server's JSON still decodes
```

To run the app with a made-up trip and no server, add `-demo` to the launch arguments.
