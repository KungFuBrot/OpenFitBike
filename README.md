# OpenFitBike

Idea for an Android cycling app built with Flutter: route planning and tour recording like [Komoot](https://www.komoot.com/), health data through [Health Connect](https://developer.android.com/health-and-fitness/health-connect), and data from a Fitbit Air tracker.

**Status:** idea. No code yet.

## Possible features

1. Record a ride with GPS: map, distance, speed, elevation.
2. Show heart rate and other data from the Fitbit Air, read through Health Connect.
3. Save rides to Health Connect (cycling session with route).
4. Plan routes for bikes and follow them.

## Building blocks

- Fitbit Air: a native Android app can access its data through Health Connect. A Flutter app gets there through a plugin.
- [health](https://pub.dev/packages/health) package: Health Connect access, including workout routes.
- Health Connect types: exercise session (biking), route, heart rate, speed, distance, power, cadence.
- Map and routing: not chosen. Open data from OpenStreetMap is the natural candidate.

## Open questions

- **Live heart rate:** does the Fitbit Air data reach Health Connect during a ride, or only after syncing? Test this first, because it decides what the ride screen can show.
- Which routing service and offline maps?
- Record only first, and add route planning later?
