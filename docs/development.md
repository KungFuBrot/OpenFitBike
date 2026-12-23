# Development

## Structure

| Folder | Content |
|---|---|
| `lib/models.dart` | Tours, track points, health samples, planned routes |
| `lib/logic/` | Calculations without Flutter: distances, statistics, route tracking |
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

**Places in between.** BRouter gets all points in one request. The app then finds where the route passes each place, so the navigation knows which ones are still ahead. After leaving the route, only those stay in the new one. A new place goes where it costs the smallest detour, and can be dragged elsewhere.

**Public services.** Map tiles, search and routing come from free, donation-funded servers. All addresses are in `lib/config.dart`. Fine for personal use. An app store release would need its own servers or a provider.

## Limits

- Planning, search and new routes need internet. A running navigation continues without it, but only map parts seen before are shown.
- BRouter's public server refuses very long routes. 68 km worked in a test.
- Portrait only.
- Elevation comes from GPS, so the ascent of a tour is an estimate.
- Health data is excluded from Android's cloud backup, so export tours before changing phones.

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

## Hiking

Tours, storage, files and routes already carry a sport. Still missing: a choice of sport when starting and planning, and a hiking profile in `RoutingService.route`.
