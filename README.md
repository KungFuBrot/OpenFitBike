# OpenFitBike

Idea for an Android cycling app built with Flutter: route planning and tour recording like [Komoot](https://www.komoot.com/), health data through [Health Connect](https://developer.android.com/health-and-fitness/health-connect), and heart rate from a Fitbit Air tracker.

**Status:** idea. No code yet.

## Possible features

1. Record a ride with GPS: map, distance, speed, elevation.
2. Show heart rate from the Fitbit Air.
3. Save rides to Health Connect (cycling session with route).
4. Plan routes for bikes and follow them.

## Building blocks

- [health](https://pub.dev/packages/health) package: Health Connect access, including workout routes.
- Health Connect types: exercise session (biking), route, heart rate, speed, distance, power, cadence.
- Map and routing: not chosen. Open data from OpenStreetMap is the natural candidate.

## Open questions

- **Fitbit Air data:** can a third-party app get its heart rate, live over Bluetooth or later through Health Connect? Not confirmed as of 2026-12-21. Test this first, because feature 2 depends on it.
- Which routing service and offline maps?
- Record only first, and add route planning later?
