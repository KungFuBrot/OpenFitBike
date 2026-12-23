# OpenFitBike

Android cycling app built with Flutter. It shows live health data, records rides with GPS and guides along bike routes. The app's texts are in German.

**Status:** first version. Tested with automated tests and simulated sensors, not yet on a phone with a real Fitbit Air.

## Features

- **Live:** heart rate over Bluetooth, plus resting heart rate, HRV, oxygen, breathing rate, steps and calories from Health Connect.
- **Record:** GPS track and health data between start and stop, saved on the phone.
- **Tours:** map, numbers and charts of every tour. Export and import as GPX or as a file with all data.
- **Plan and navigate:** route from start to destination, with or without a preference for cycle paths, and turn-by-turn guidance.

## Fitbit Air

Health data takes two ways into the app:

| Way | When it arrives | Set up |
|---|---|---|
| Bluetooth heart rate | live, every second | Google Health: Connections → Fitbit Air → Share heart rate. Then "Verbinden" in the app. |
| Health Connect | after Google Health has synced the band | "Zugriff erlauben" in the app |

A tour gets its missing health data from Health Connect later, when the band has synced.

## Build

Needs Flutter 3.50 and an Android phone with Android 9 or newer.

```sh
flutter build apk --release --target-platform android-arm64
flutter install
```

Try it in a browser with simulated sensors:

```sh
flutter run -d chrome --dart-define=DEMO=true
```

## Next

- Hiking
- Evaluation of the health data

How it works inside: [docs/development.md](docs/development.md). Maps and routes use [OpenStreetMap](https://www.openstreetmap.org/copyright) data, [BRouter](https://brouter.de) and [Photon](https://photon.komoot.io).
