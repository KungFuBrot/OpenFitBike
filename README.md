# OpenFitBike

Android app for cycling and hiking, built with Flutter. It shows live health data, records tours with GPS, guides along routes and evaluates your training. The app's texts are in German.

**Status:** early version. Map, live heart rate, also with a locked screen, and the values from Health Connect work on a phone with a Fitbit Air. Recording with the screen off is not confirmed there yet.

## Features

- **Live:** heart rate over Bluetooth, coloured by its height, plus resting heart rate, HRV, oxygen, breathing rate, temperature, blood pressure, VO₂max, steps and calories from Health Connect. Each value has a page with its history, what it says and what is usual.
- **Sleep:** sleep index with sleep stages over the night. The band recognises the sleep, the app reads it from Health Connect.
- **Record:** bike tours and hikes with GPS track and health data between start and stop, on a hike with live steps. Each bike tour remembers its bike.
- **Tours:** map, average and top speed, elevation profile, heart rate zones, calories and a rough estimate of the power on the pedals. Export and import as GPX or as a file with all data.
- **Plan and navigate:** route from start to destination with places in between, or as a round trip. Prefers cycle paths even when the way gets longer, and ground that suits your bike. Colours on the route show the kind of way or the ground. With turn-by-turn guidance.
- **Ready-made tours:** follow a GPX file, or a signposted cycle route or hiking trail nearby. The app leads you to its beginning and back to its line when you leave it.
- **Analysis:** kilometres today, this week, month, year and altogether, distance, time and ascent per week, month or year, and heart rate zones.
- **Body data:** weight log, height, age and bike. Optional, for the estimates. They stay on the phone.
- **Map:** sharp vector map with highlighted cycle paths or trails, tilted while navigating. The classic OpenStreetMap map is a choice in the settings.
- **Dark mode:** follows the phone or your own choice, with a dark map.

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
| Health Connect: sleep, resting heart rate, HRV, steps and more | after Google Health has synced the band | Google Health: Connections → Partner apps → Sync your favorite health apps → Set up. Then "Zugriff erlauben" in the app. |

**Values missing?** Tap "Werte und Zugriff" in the settings. It shows what Health Connect holds of each kind. Google Health does not pass on oxygen, active calories and blood pressure.

**Gaps with the screen off?** Tap the Bluetooth icon on the live page and "Dauerhaft laufen lassen", so that Android does not stop the app to save battery.

**Who can read the data?** Health Connect keeps it on the phone and asks for each app separately. Under "App permissions" there you can take the access from every other app. OpenFitBike only reads, and sends no health data to the internet.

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

How it works inside: [docs/development.md](docs/development.md). Maps and routes use [OpenStreetMap](https://www.openstreetmap.org/copyright) data, [OpenFreeMap](https://openfreemap.org) with [OpenMapTiles](https://www.openmaptiles.org), [BRouter](https://brouter.de), [Photon](https://photon.komoot.io) and [Overpass](https://overpass-api.de).
