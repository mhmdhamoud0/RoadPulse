# RoadPulse

**A driving companion that detects and records road problems: potholes, speed bumps and traffic jams.**

RoadPulse uses the phone's accelerometer and GPS to detect bumps automatically while you drive, lets you report traffic in one tap, and shows everything on a map, in a filterable log and in a shareable report.

CSCI410 Mobile Application – Project 1 · Flutter / Dart · Android

---

## Features

| Screen | What it does |
|---|---|
| **Home Map** | Every recorded problem as a colored pin (red pothole, amber bump, blue traffic), your live position, zoom controls and three map styles: Color, Dark and Satellite. |
| **Drive Mode** | Live speed gauge, live "road shock" meter, start/stop detection, bumps counted per drive, one-tap *Mark pothole*. Bumps are detected automatically from the real accelerometer and saved with their GPS position. |
| **Report Traffic** | Type the road name, choose *Slow / Heavy / Blocked*, save. A map pin is added if GPS is available. |
| **Alerts** | Your recorded problems sorted by distance from where you are now ("Pothole on Hamra Street, 350 m away"). |
| **My Road Log** | Full history with *All / Potholes / Bumps / Traffic* filters. Tap a record to see details, name the place, relabel a bump as a pothole, or delete it. |
| **Export Report** | Totals, traffic severity breakdown, a ranking of the worst places, and **Share report** (as text through Android's share menu). |

### How bump detection works
The detection logic is in `lib/services/sensor_service.dart` (`BumpDetector`). For each accelerometer reading (about 50 per second):
1. A **low-pass filter** tracks the direction of gravity, so it works however the phone is mounted.
2. Gravity is subtracted, leaving only the car's movement.
3. A **dot product** keeps only the up/down part. Bumps jolt the car vertically; braking and turning are mostly sideways.
4. A jolt above the **threshold (6 m/s²)** counts as a bump. A **2-second cooldown** stops one bump being counted twice, and bumps only count above **10 km/h** (an optional *Detect while stopped* switch lets you test indoors).

All values can be tuned in `lib/utils/app_constants.dart`.

### No database, no backend
As required by the assignment, RoadPulse has **no database** (local or online), no Firebase and no backend server. Records are kept **in memory** while the app runs and are cleared when it closes. Use **Share report** to keep a copy.

The only network use is downloading map images from OpenStreetMap (and from MapTiler for the optional satellite view).

---

## Getting started

### Requirements
- [Flutter](https://docs.flutter.dev/get-started/install) 3.47 or newer (Dart 3.13)
- An Android phone or emulator. Chrome also works for the interface, but a PC has no motion sensor.
- **Windows only:** turn on *Developer Mode* (Settings → System → For developers) so Flutter can build plugins.

### Run
```bash
git clone https://github.com/mhmdhamoud0/roadpulse.git
cd roadpulse
flutter pub get
flutter run
```

### Optional: satellite map
The satellite style uses a free MapTiler key, which is **not** included in this repository.
1. Create a free account at [cloud.maptiler.com](https://cloud.maptiler.com) and create an API key.
2. Copy `keys.example.json` to `keys.json` and paste your key in it. `keys.json` is git-ignored.
3. Run with:
   ```bash
   flutter run --dart-define-from-file=keys.json
   ```
Without a key, the app works normally and the Satellite option is simply hidden.

### Tests
```bash
flutter test
```
- Unit tests for the bump-detection maths and the report summary.
- Widget tests for navigation and the report-traffic flow.

---

## Project structure

```
lib/
├── main.dart                     App entry point and theme
├── models/
│   └── road_incident.dart        Data model (type, time, place, position…)
├── services/
│   ├── incident_service.dart     In-memory list of records (ChangeNotifier)
│   ├── location_service.dart     GPS, permissions, speed
│   ├── sensor_service.dart       Accelerometer + BumpDetector
│   └── export_service.dart       Report summary and share text
├── screens/                      The six screens
├── widgets/                      Reusable UI: glass cards, navigation bar, incident card…
└── utils/
    ├── app_theme.dart            Colors, spacing, theme, page transitions
    ├── app_constants.dart        Tunable values (thresholds, map settings)
    └── formatters.dart           Date, time and distance text
```

**State management:** the services extend Flutter's built-in `ChangeNotifier`, and screens rebuild with `ListenableBuilder`. No extra state-management package is used.

### Packages
| Package | Used for |
|---|---|
| `sensors_plus` | Accelerometer readings |
| `geolocator` | GPS position, speed, permissions, distances |
| `flutter_map` + `latlong2` | Map and markers |
| `share_plus` | Sharing the report |

---

## Limitations
- Bump detection needs a real phone; it was tuned from typical values and may need adjusting after road testing.
- An accelerometer can't reliably tell a pothole from a speed bump, so detections are saved as **Bump** and can be relabelled in the log.
- Data is not saved between sessions (no database, by design).
- Map tiles need an internet connection.

## Credits
Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors · Satellite imagery © [MapTiler](https://www.maptiler.com/copyright/).

Author: Mohamad Hammoud
