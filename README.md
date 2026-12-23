# OpenFitBike

Android cycling app built with Flutter. It shows live health data, records rides with GPS and guides along bike routes. The app's texts are in German.

**Status:** first version. Tested with automated tests and simulated sensors, not yet on a phone with a real Fitbit Air.

## Features

- **Live:** heart rate over Bluetooth, plus resting heart rate, HRV, oxygen, breathing rate, steps and calories from Health Connect.
- **Record:** GPS track and health data between start and stop, saved on the phone.
- **Tours:** map, numbers and charts of every tour. Export and import as GPX or as a file with all data.
- **Plan and navigate:** route from start to destination with places in between, or as a round trip. With or without a preference for cycle paths, and with turn-by-turn guidance.

## Install

You need an Android phone with Android 9 or newer (64-bit).

1. On the phone, open the [latest release](https://github.com/KungFuBrot/OpenFitBike/releases/latest) and download the `.apk` file.
2. Open the file. Android asks once whether your browser may install apps: allow it.
3. Tap **Install**. If Play Protect warns about an unknown developer, choose **More details → Install anyway**. The app is not in the Play Store, so Google does not know it.
4. On Android 9 to 13, also install [Health Connect](https://play.google.com/store/apps/details?id=com.google.android.apps.healthdata). Newer versions have it built in.

**Update:** install the newer `.apk` over the old one. Your tours stay. Uninstalling deletes them, so export them first.

## Fitbit Air

Health data takes two ways into the app:

| Way | When it arrives | Set up |
|---|---|---|
| Bluetooth heart rate | live, every second | Google Health: Connections → Fitbit Air → Share heart rate. Then "Verbinden" in the app. |
| Health Connect | after Google Health has synced the band | "Zugriff erlauben" in the app |

A tour gets its missing health data from Health Connect later, when the band has synced.

## Build it yourself

Needs Flutter 3.50. With the phone connected over USB and USB debugging on:

```sh
flutter build apk --release --target-platform android-arm64
flutter install
```

Your own build has another signature than the published one. Uninstall that one first, and export your tours before.

Try it in a browser with simulated sensors:

```sh
flutter run -d chrome --dart-define=DEMO=true
```

## Next

- Hiking
- Evaluation of the health data

How it works inside: [docs/development.md](docs/development.md). Maps and routes use [OpenStreetMap](https://www.openstreetmap.org/copyright) data, [BRouter](https://brouter.de) and [Photon](https://photon.komoot.io).
