# Development

## Structure

| Folder | Content |
|---|---|
| `lib/models.dart` | Tours, track points, health samples, planned routes |
| `lib/logic/` | Calculations without Flutter: distances, statistics, route tracking, analysis |
| `lib/services/` | Health Connect, Bluetooth sensor, GPS, routing. Each sensor has an interface, so tests and the demo can replace it. |
| `lib/data/` | SQLite storage, GPX and JSON files |
| `lib/controllers/` | State of the live view, recording, navigation and tour list |
| `lib/ui/` | Screens |
| `lib/demo/` | Simulated sensors |

## Decisions

**Two sources for the heart rate.** Google Health writes to Health Connect only after it has synced the band, and Google documents no schedule for that. So Health Connect cannot be the live source. The Fitbit Air can share its heart rate over the standard Bluetooth heart rate profile ([Google's guide](https://support.google.com/googlehealth/answer/14236705)), and the app uses that. In a tour the Bluetooth values win, and Health Connect fills the gaps.

**Late data.** The app reads Health Connect for the time of a tour when it ends, at every app start for tours of the last two days, and on request. A later read never removes data that is already saved.

**Read only.** The app writes nothing into Health Connect.

**Recording with the screen off.** GPS runs in geolocator's foreground service, which keeps the app alive. Data is saved every five seconds. Swiping the app away ends the recording. The next start then saves the tour up to that point.

**Preferring cycle paths.** No single BRouter profile was best on five test routes. With the switch on, the app asks for `trekking` with and without `consider_traffic` and takes the answer with more cycle path, less main road and no long detour. With the switch off it uses `fastbike`. Measured on 2026-12-23, share of cycle path / main road without cycle path:

| Route | On | Off |
|---|---|---|
| Berlin, short | 67 % / 1 % | 63 % / 27 % |
| Berlin, across | 88 % / 1 % | 64 % / 24 % |
| Hamburg | 41 % / 8 % | 56 % / 16 % |
| Munich | 85 % / 2 % | 71 % / 5 % |
| Countryside near Göttingen | 47 % / 12 % | 10 % / 50 % |

**Hiking.** Uses BRouter's `hiking-mountain` profile, limited to SAC scale T2, so without exposed paths. With the switch on, `path_preference` is 20. On three test routes that raised the share of footpaths from 57 to 85 % (Brocken), 52 to 71 % (Bastei) and 97 to 98 % (Grunewald). BRouter's walking times are optimistic, so the app calculates them after DIN 33466, without breaks. On a hike, slower movement still counts as moving.

**Heart rate zones.** Five zones from 50 % of the maximum heart rate up, in steps of 10 %. The maximum is a measured value or estimated as 208 - 0.7 x age (Tanaka 2001). Each tour stores the seconds per heart rate instead of the zones, so a new maximum also corrects old tours.

**Calories.** Measured values from Health Connect go first. Without them the app estimates, and marks the number with ≈. With a heart rate for at least half of the tour it uses the formula of [Keytel et al. 2005](https://pubmed.ncbi.nlm.nih.gov/15966347/). Otherwise it uses the speed (Compendium of Physical Activities) on the bike, and the walking equation of the American College of Sports Medicine on a hike. Estimates are calculated for display and not stored, so new body data also corrects old tours. Each tour uses the weight of its time.

**Power on the pedals.** Rolling resistance, air drag, climbing and acceleration, over stretches of 30 s, divided by 0.96 for the drivetrain. Drag and rolling values per kind of bike are assumptions (`BikeKind` in `lib/logic/effort.dart`). Wind, drafting and the surface are unknown. GPS heights are averaged over 300 m, because an error of one metre in 30 s is already 30 W. In a test with simulated height errors the mean stayed within 15 % below and 25 % above the right value. No estimate for e-bikes.

**Trends.** Resting heart rate and HRV are read from Health Connect each time and not stored. Health Connect gives an app only data from 30 days before the permission was granted, so the 90 days fill up over time.

**Two maps.** `RideMap` shows the vector map (`VectorMap`, MapLibre with OpenFreeMap) or the classic one (`ClassicMap`, flutter_map with pictures from OpenStreetMap). The classic one is the way out if a phone has trouble with the new one, and it is what the widget tests use, because they have no map engine. `map_style.dart` prepares the downloaded style: German names, highlighted ways, brighter night colours and the app's own layers. Styles are stored for a week, so the way also shows without internet.

**Java 21.** maplibre_gl asks for it but uses nothing newer than Java 17. `android/build.gradle.kts` compiles it for 17. Try to remove that part after an update of the package.

**Sleep.** The band recognises sleep and its stages, and Google Health passes them on. The app's index from 0 to 100 has up to 50 points for the duration (none for 4 h, full for 7.5 h), 25 for deep and REM sleep (15 to 40 % of the sleep) and 25 for calm (70 to 92 % of the time in bed asleep). These limits are a rule of thumb. The page shows the points of each part.

**Live HRV.** Some sensors send the times between heartbeats along with the heart rate. Then the app calculates the RMSSD of the last five minutes. Whether the Fitbit Air does is not tested yet.

**Steps on a hike** come from the step counter of the phone. Samples the app measured itself are never replaced by a later read of Health Connect.

**The bike belongs to the tour.** The kind of bike changes the power estimate a lot: 25 km/h on the flat take about 105 W on a road bike and 193 W on a mountain bike.

**Places in between.** BRouter gets all points in one request. The app then finds where the route passes each place, so the navigation knows which ones are still ahead. After leaving the route, only those stay in the new one. A new place goes where it costs the smallest detour, and can be dragged elsewhere.

**Public services.** Map tiles, search and routing come from free, donation-funded servers. All addresses are in `lib/config.dart`. Fine for personal use. An app store release would need its own servers or a provider.

## Speed

Measured with `flutter test benchmark/screens_benchmark.dart` and a tour of four hours. Debug mode on a computer, so only good for comparing. Not yet measured on a phone.

| | Before | After |
|---|---|---|
| One second of recording | 278 ms | 38 ms |
| Drawing the page of the tour again | 339 ms | 49 ms |

What keeps it fast:

- Tabs open on first use, and hidden tabs rest (`FadingTabs`, `VisibleBuilder`). Before, all five pages were built again every second.
- The way on the map is simplified to 2 m, and its layer is only rebuilt when points change.
- `TourView` prepares the page of a tour once, for long tours in another isolate.
- Nothing animates all the time during a tour, because that would cost battery. Only the heart on the live page keeps beating, and only while it is visible.
- With reduced motion switched on in Android, the app skips its animations.

## Limits

- Planning, search and new routes need internet. A running navigation continues without it, but only map parts seen before are shown.
- BRouter's public server refuses very long routes. 68 km worked in a test.
- Portrait only.
- In a browser, dialogs above the vector map get no clicks. The demo starts with the classic map for that reason.
- Elevation comes from GPS, so the ascent of a tour is an estimate.
- Health data is excluded from Android's cloud backup, so export all tours before changing phones. The app's own format then also holds the weight log. A single exported tour does not, because it is often given to others.

## Tests

```sh
flutter analyze
flutter test
```

To speed up the simulated ride, add `--dart-define=DEMO_SPEED=4`.

## Release

Published versions are signed with a key outside the repository: `keys/openfitbike/key.properties` in the home folder, with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. Android accepts an update only with the same key. Without this file the release build uses the debug key.

1. Raise `version` in `pubspec.yaml` (also the number after `+`) and `appVersion` in `lib/config.dart`.
2. `flutter analyze`, `flutter test`, `flutter build apk --release --target-platform android-arm64`
3. `gh release create v1.2.3 OpenFitBike-1.2.3.apk`
