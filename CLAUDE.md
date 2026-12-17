# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Time for Coffee! is a Swiss public transport departure times app for iOS and watchOS. It displays real-time departure information from Swiss public transport stations using the Swiss Transport Open Data API.

## Build Requirements

- **Xcode 16+** (or compatible version)
- **iOS Deployment Target**: 17.0
- **watchOS Deployment Target**: 9.0
- **Swift**: 5.0
- **CocoaPods**: 1.16+

## Build Commands

```bash
# Install dependencies (requires CocoaPods)
LANG=en_US.UTF-8 pod install

# Build and run via Xcode
open timeforcoffee.xcworkspace

# Build from command line (use simulator ID for reliability)
xcodebuild -workspace timeforcoffee.xcworkspace -scheme timeforcoffee -destination 'platform=iOS Simulator,id=4D520846-3E4C-4865-83AC-9211F02B5071'

# Alternative: build for any iOS simulator (useful when specific device unavailable)
xcodebuild -workspace timeforcoffee.xcworkspace -scheme timeforcoffee -destination 'generic/platform=iOS Simulator'
```

**Note:** Use simulator IDs rather than names for more reliable builds. The ID `4D520846-3E4C-4865-83AC-9211F02B5071` corresponds to iPhone 15 Pro (iOS 17.5). Run `xcrun simctl list devices` to see available simulators and their IDs.

Always use `timeforcoffee.xcworkspace` (not `.xcodeproj`) to ensure CocoaPods dependencies are included.

The `LANG=en_US.UTF-8` prefix may be needed if CocoaPods reports encoding errors.

## Architecture

### Multi-Target Structure

The project has multiple targets sharing code through frameworks:

- **timeforcoffee** - Main iOS app
- **timeforcoffeeKit** - Shared framework for iOS (stations, departures, API, data storage)
- **timeforcoffeeKitWatch** - Shared framework for watchOS (subset of Kit with watch-specific implementations)
- **Time for Coffee! WatchOS 2 App Extension** - watchOS app
- **timeforcoffeeWidget** - WidgetKit home screen widget extension
- **NextDeparturesIntent/UI/Watch** - Siri shortcuts and intents

### Core Data Models

- **TFCStation** / **TFCStationBase** - Station with coordinates, departures, favorites, filtering
- **TFCDeparture** - Single departure with line, destination, scheduled/realtime times, colors
- **TFCPass** - Passlist (intermediate stops) for a departure
- **TFCStationModel** - CoreData entity for persistent station storage

### Key Singletons

- `TFCDataStore.sharedInstance` - iCloud key-value storage, WatchConnectivity, CoreData context
- `TFCFavorites.sharedInstance` - Favorite stations management and geofencing
- `TFCLocationManager` - Location services wrapper (different implementations for iOS/watchOS)
- `TFCCache.objects` - PINCache instances for stations and API calls

### API Layer

- **APIController** - Fetches data from transport.opendata.ch and tfc.chregu.tv APIs
- Implements `APIControllerProtocol` for async callback pattern
- Uses PINCache for response caching

### Data Flow

1. Station search/nearby uses `TFCStationsUpdate` with location
2. APIController fetches from transport.opendata.ch (search) or tfc.chregu.tv (departures)
3. Results parsed via SwiftyJSON into TFCStation/TFCDeparture objects
4. Stations cached in PINCache with keys like `dept_{st_id}` for departures
5. Favorites synced via iCloud NSUbiquitousKeyValueStore
6. WatchConnectivity syncs favorites and complications between iOS/watchOS

### Platform-Specific Code

- iOS-only code uses `#if os(iOS)` guards
- watchOS-only code uses `#if os(watchOS)` guards
- TFCStation extends TFCStationBase with iOS-specific features (walking distance via MKDirections, CoreSpotlight indexing)
- timeforcoffeeKitWatch has simplified implementations (TFCLocationManager, TFCDataStore)

### WidgetKit Widget (timeforcoffeeWidget)

The widget uses WidgetKit with AppIntentConfiguration and supports both home screen and lock screen widgets:

**Supported Widget Families:**

- Home screen: `systemSmall`, `systemMedium`, `systemLarge`
- Lock screen: `accessoryCircular`, `accessoryRectangular`, `accessoryInline`

**Display Modes:**

- Nearest Favorite - Shows departures from the closest favorite station
- Nearest Station - Shows departures from the closest station
- Nearby Stations - Shows a list of nearby stations with next departures
- Specific Station - Choose a specific favorite station to display

**Key Files:**

- `timeforcoffeeWidget.swift` - Widget entry point and configuration
- `DepartureTimelineProvider.swift` - AppIntentTimelineProvider for widget updates
- `DepartureEntry.swift` - TimelineEntry model with departures and nearby stations
- `WidgetDataFetcher.swift` - API calls and data fetching for widget
- `WidgetLocationManager.swift` - Location services for widget
- `Views/` - SwiftUI views for small, medium, and large widget sizes
- `Views/LockScreenViews.swift` - Lock screen widget views (circular, rectangular, inline)

**Data Sharing:**

- Uses App Group `group.ch.opendata.timeforcoffee` for shared UserDefaults
- Accesses TFCDataStore for favorites and filter settings
- Calls `synchronize()` on UserDefaults to ensure cross-process data consistency

## Key External Dependencies (CocoaPods)

- MGSwipeTableCell - Swipeable table cells for favorite/filter actions
- SwipeView - Horizontal paging for stations list

## API Endpoints

- Departures: `https://tfc.chregu.tv/api/ch/stationboard/{st_id}`
- Station search (CH): `https://tfc.chregu.tv/api/zvv/stations/{query}*`
- Station search (outside CH): `https://transport.opendata.ch/v1/locations?type=station&query={query}*`
- Passlist: `https://tfc.chregu.tv/api/ch/connections/{st_id}/{dest}/{date}`

## Deep Linking

The app uses `timeforcoffee://` URL scheme:

- `timeforcoffee://station?id={stationId}&name={stationName}` - Open a specific station
- `timeforcoffee://nearby` - Open nearby stations view

## App Life Cycle (UIScene)

The iOS app uses the UIScene life cycle. An app built with the iOS 27 SDK (Xcode 27) does not launch on iOS 27 without it; UIKit ends it with "Application failed to launch: UIScene life cycle is required for apps built with this SDK". App Review rejected build 1.32 (309) for that in December 2026 ("the app automatically closes after launch").

- `SceneDelegate` is at the bottom of `timeforcoffee/AppDelegate.swift`. `UIApplicationSceneManifest` in `timeforcoffee/Info.plist` declares it and names the storyboard. UIKit creates the window, and the SceneDelegate passes it to `AppDelegate.window`.
- UIKit no longer calls the AppDelegate for active / background changes, URLs, user activities (Spotlight, Siri) and Home Screen shortcut items. They arrive in the SceneDelegate, which calls `handleOpen(_:)`, `handleUserActivity(_:)` and `handleShortCutItem(_:)` on the AppDelegate.
- What the app was launched with comes in `connectionOptions` of `scene(_:willConnectTo:options:)`, not through the `scene(_:openURLContexts:)` and `scene(_:continue:)` callbacks. The SceneDelegate keeps it and handles it in `sceneDidBecomeActive`, when the UI is up.
- The life cycle notifications (`UIApplicationDidBecomeActiveNotification` etc.) that the view controllers observe are still posted.

A second crash on iOS 27: setting a delegate on `FileManager.default` ends the process with SIGTRAP in `-[NSFileManager setDelegate:]`. Seen with an Xcode 27.3 build on iOS 27.3; the same build ran on iOS 26.2, so whether the SDK or the OS decides is not known. The station database install in `TFCDataStoreBase.persistentStoreCoordinator` did that, so the app crashed on its first database access after an install or a `dbVersion` bump. The widget, the intents and the watch app share that code. If a file manager delegate is ever needed, create an own `FileManager()` for it.

## Debugging

Use the `DLog()` function in `timeforcoffeeKit/Logging.swift` for debug output:

```swift
DLog("message")                    // Console output (debug builds only)
DLog("message", toFile: true)      // Also writes to file for watchOS debugging
```

## Cache Keys

The app uses PINCache with these key patterns:

- `dept_{st_id}` - Cached departures for a station
- `stations/{query}` - Cached station search results
- `stationsinfo/{id}` - Cached station metadata

## Station Database Refresh

Station names start out from the bundled `timeforcoffeeKit/SingleViewCoreData.sqlite` (git LFS), which lives in the App Group container shared by app, widget and intents. Favorites (`favorites3`) and the PINCache station cache store only IDs.

Renamed stops update themselves: `TFCStationBase.stationName(fromDepartures:st_id:)` takes `meta.station_name` from each stationboard response, and `didReceiveAPIResults` writes it to CoreData when it differs. The widget only uses it for display. No extra request is made. A name is only trusted when the response has departures and `meta.station_id` equals the requested ID:

- Without departures, the server falls back to its own DB name or to an error text such as "… Station does not exist anymore".
- Some stations, e.g. Basel SBB and Luzern, are answered with an alternative ID.

Names therefore follow the timetable backend (ZVV for the Zürich area, search.ch or OTD elsewhere), not DiDok. About 1–2% differ in style, e.g. "Zürich, Bahnhof Altstetten N" vs DiDok "Zürich Altstetten, Bahnhof N". A DB refresh with a `dbVersion` bump resets the names to DiDok until the next departures fetch.

The API server keeps its own copy, `../timeforcoffee-api/stations.sqlite`, which the importer writes to. It decides the backend (zvv, search, otd), and its `ZINGTFSSTOPS` gates departures: a known station with `ZINGTFSSTOPS` NULL gets `"<name>. Station does not exist anymore"` and no departures, while an unknown ID falls back to zvv.

Refresh after each timetable change (mid-December) or when stops get renamed:

1. Download sources into `stations-importer/`:
   - `dienststellen_actualdate.csv` ← `actual-date-swiss-service-point.csv` from <https://data.opentransportdata.swiss/en/dataset/service-point-v2>. The older `service-points-actual-date` dataset is frozen at 2026-06-30, so don't use it.
   - `stops.txt` ← from the newest zip of `timetable-{YEAR}-gtfs2020`, where YEAR is the timetable year (from mid-December, the next calendar year). Since fp2027, `stop_id` is a SLOID and the UIC number is in the `didok` column; `didok2020.php` handles both formats.
2. Back up `../timeforcoffee-api/stations.sqlite` (the master DB, which the importer changes in place).
3. Reset the import flags, or existing rows are skipped and renames are not applied: `sqlite3 ../timeforcoffee-api/stations.sqlite "UPDATE ZTFCSTATIONMODEL SET UPDATE2020=NULL, ZINGTFSSTOPS=NULL"`
4. From `stations-importer/`, run `php didok2020.php` and then `php copydb-from-tramboard.php`, each with its output redirected to a log file. copydb deletes all rows before it inserts, so never pipe it through `head`: a broken pipe kills it halfway and leaves a partial DB. It only copies rows with `ZINGTFSSTOPS` set, i.e. stops that are in the GTFS. Its warnings about a missing `zvv_to_sbb`, `ZAPIID`, `ZAPIKEY` or `ZTFCDEPARTURE` and the `escapeString(null)` deprecations are harmless.
   - A December GTFS often lacks summer-only services. Before copying, set `ZINGTFSSTOPS=1` again for removed stops that are still a valid CH `stopPoint` in DiDok and whose `meansOfTransport` is BOAT, CABLE_CAR, CHAIRLIFT or CABLE_RAILWAY. Otherwise lake boats and lifts drop out of the app and the API until the next refresh.
5. Bump `dbVersion` in `timeforcoffeeKit/TFC.plist`. Without the bump, existing installs keep their old copy of the DB.
6. Diff the old and new app DB by `ZID` (added, removed and renamed stations) and check the removed list for anything major.
7. Commit `stations.sqlite` in the API repo and deploy it separately.

## Async Patterns

API calls use a delegate callback pattern:

```swift
class MyController: APIControllerProtocol {
    lazy var api: APIController = APIController(delegate: self)

    func didReceiveResults(_ results: JSONValue, context: Any?,
                          urlHash: String, status: APIStatus) {
        // Handle results
    }
}
```

## TestFlight Deployment

**For now, Chregu uploads TestFlight builds manually in Xcode** (Organizer → Distribute App → App Store Connect → Upload). Don't run `scripts/upload-testflight.sh` on your own. Bump the version and build number, commit and push, and then leave the upload to him; `open build/timeforcoffee.xcarchive` adds an existing archive to the Organizer. Why (December 2026, Xcode 27.3, build 1.32 (309)):

- The script's export hung in `codesign`, and so did Xcode's own upload. The cause was not the script: the Mac had run out of pipe buffer memory, see "Troubleshooting: Codesign Hangs" below.
- `ExportOptions.plist` has `destination: upload`, so the export step itself uploads and leaves no `.ipa` behind. The script then reports "Export failed - no IPA found" even when the upload worked, and its `altool` step never runs.
- App Store Connect rejects a build whose `CFBundleShortVersionString` is already approved ("train version is closed"). Raise the version in the 10 Info.plists and the 2 `MARKETING_VERSION` entries in the project file.

### Before an Upload: Run on the Newest iOS Simulator

Launch every build once on a simulator of the newest iOS before it is uploaded. Each new SDK turns earlier warnings into launch failures. Both crashes of build 1.32 (309) showed only on iOS 27 and not on iOS 26, and App Review tests on the newest iOS. A rejected build needs a new build number; the version can stay.

```bash
# install a missing simulator runtime (iOS about 9 GB, watchOS about 4 GB)
xcodebuild -downloadPlatform iOS
xcrun simctl list devices available

xcodebuild -workspace timeforcoffee.xcworkspace -scheme timeforcoffee -configuration Release \
  -destination 'platform=iOS Simulator,id=<udid>' -derivedDataPath <dir> build
xcrun simctl boot <udid>
xcrun simctl install <udid> <dir>/Build/Products/Release-iphonesimulator/timeforcoffee.app
xcrun simctl launch <udid> ch.opendata.timeforcoffee

# still running after a few seconds? An empty result means it crashed.
xcrun simctl spawn <udid> launchctl list | grep UIKitApplication:ch.opendata.timeforcoffee
# crash reports of simulator runs, with the backtrace
ls -t ~/Library/Logs/DiagnosticReports | grep timeforcoffee
```

To test deep links, use `xcrun simctl openurl <udid> "timeforcoffee://station?id=8503610&name=Triemli"`, once with the app running and once after `xcrun simctl terminate`. The simulator first shows an "Open in Time for Coffee?" dialog that nobody taps in a scripted run. Approve the URL scheme beforehand, while the simulator is shut down:

```bash
/usr/libexec/PlistBuddy -c "Add :com.apple.CoreSimulator.CoreSimulatorBridge-->timeforcoffee string ch.opendata.timeforcoffee" \
  ~/Library/Developer/CoreSimulator/Devices/<udid>/data/Library/Preferences/com.apple.launchservices.schemeapproval.plist
```

To test an update from an older station database, set `installedDBVersion` back in `Library/Preferences/ch.opendata.timeforcoffee.local` of the app's data container (`xcrun simctl get_app_container <udid> ch.opendata.timeforcoffee data`) with `xcrun simctl spawn <udid> defaults write <path> installedDBVersion -int <old>` and launch again. The value must be back at the current `dbVersion` afterwards.

Use `scripts/upload-testflight.sh` to archive, export, and upload to TestFlight from the command line.

### Setup

Copy `.env.example` to `.env` and fill in your credentials:

```bash
cp .env.example .env
# Edit .env with your values
./scripts/upload-testflight.sh
```

### Option 1: Apple ID + App-Specific Password

Get app-specific password from <https://appleid.apple.com> → Sign-In and Security → App-Specific Passwords

```bash
APPLE_ID=your@email.com APPLE_APP_PASSWORD=xxxx-xxxx-xxxx-xxxx ./scripts/upload-testflight.sh
```

### Option 2: App Store Connect API Key (Recommended)

No 2FA prompts, better for CI/CD:

1. Create API key at <https://appstoreconnect.apple.com/access/api>
2. Download the `.p8` key file
3. Run:

```bash
ASC_KEY_ID=XXXXXXXXXX \
ASC_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx \
ASC_KEY_PATH=~/.keys/AuthKey_XXXXXXXXXX.p8 \
./scripts/upload-testflight.sh
```

### Manual Steps

```bash
# 1. Archive
xcodebuild archive \
  -workspace timeforcoffee.xcworkspace \
  -scheme timeforcoffee \
  -archivePath build/timeforcoffee.xcarchive \
  -destination 'generic/platform=iOS'

# 2. Export IPA
xcodebuild -exportArchive \
  -archivePath build/timeforcoffee.xcarchive \
  -exportPath build/export \
  -exportOptionsPlist ExportOptions.plist

# 3. Upload
xcrun altool --upload-app -f build/export/timeforcoffee.ipa -t ios \
  -u "your@email.com" -p "xxxx-xxxx-xxxx-xxxx"
```

### Troubleshooting: Codesign Hangs

Symptom: the export (script or Xcode Organizer) sits at "Signing timeforcoffeeKitWatch.framework…" forever, with `codesign` at 0% CPU. That framework is simply the first item to be signed.

Cause found in December 2026 (Xcode 27.3): the Mac had run out of kernel memory for pipe buffers. A new pipe then stays at 512 bytes and cannot grow. `codesign -vvv` prints one line, blocks on the second, and Xcode only reads the output after `codesign` exits, so both wait forever. The hog was the "Logitech Presentation" app, which held 231 dead pipes with 64 KB each (about 15 MB) after 2.5 days of uptime. Killing it fixed the upload at once. Certificate, keychain, `trustd` and `securityd` were fine, and killing them did not help.

First, check whether pipes can still grow. A healthy Mac prints about 65000, an affected one prints 300:

```bash
python3 -c "
import os, fcntl
r, w = os.pipe(); fcntl.fcntl(w, fcntl.F_SETFL, os.O_NONBLOCK); n = 0
try:
    while n < 70000: n += os.write(w, b'x' * 300)
except BlockingIOError: pass
print(n)"
```

Then find the process that holds the most pipes, and quit it:

```bash
lsof -nP | awk '$5=="PIPE"{c[$1" "$2]++} END{for(k in c) print c[k], k}' | sort -rn | head
```

Finally kill the stuck `codesign` (`pkill -f "codesign -f -s"`) and start the upload again. A `codesign` that was already blocked does not recover by itself.

The same exhaustion can hang any tool that reads a child's output through a pipe, not only `codesign`. See <https://developer.apple.com/forums/thread/828306>.

Older workaround, from before the cause was known. It did not help in December 2026:

```bash
sudo killall -9 codesign
sudo killall -9 trustd
sudo killall -9 securityd
```
