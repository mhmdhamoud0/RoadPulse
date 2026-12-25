# RoadPulse

**A driving companion that detects and records road problems: potholes, speed bumps and traffic jams.**

RoadPulse uses the phone's accelerometer and GPS to detect bumps automatically while you drive, lets you report traffic in one tap, and shows everything on a map, in a filterable log and in a shareable report.

Flutter / Dart · Android

---

## Features

| Screen | What it does |
|---|---|
| **Home Map** | Every recorded problem as a colored pin (red pothole, amber bump, blue traffic), your live position, zoom controls and three map styles: Color, Dark and Satellite. |
| **Drive Mode** | Live speed gauge, live "road shock" meter, start/stop detection, bumps counted per drive, one-tap *Mark pothole*. Bumps are detected automatically from the real accelerometer and saved with their GPS position. |
| **Report Traffic** | Type the road name, choose *Slow / Heavy / Blocked*, save. A map pin is added if GPS is available. |
| **Alerts** | Problems recorded by you and nearby drivers, sorted by distance from where you are now ("Pothole on Hamra Street, 350 m away"). |
| **My Road Log** | Full history with *All / Potholes / Bumps / Traffic* filters. Tap a record to see details, name the place, relabel a bump as a pothole, or delete it. |
| **Export Report** | Totals, traffic severity breakdown, a ranking of the worst places, and **Share report** (as text through Android's share menu). |

### How bump detection works
The detection logic is in `lib/services/sensor_service.dart` (`BumpDetector`). For each accelerometer reading (about 50 per second):
1. A **low-pass filter** tracks the direction of gravity, so it works however the phone is mounted.
2. Gravity is subtracted, leaving only the car's movement.
3. A **dot product** keeps only the up/down part. Bumps jolt the car vertically; braking and turning are mostly sideways.
4. A jolt above the **threshold (6 m/s²)** counts as a bump. A **2-second cooldown** stops one bump being counted twice, and bumps only count above **10 km/h** (an optional *Detect while stopped* switch lets you test indoors).

All values can be tuned in `lib/utils/app_constants.dart`.

### Online database (optional)
Records are saved in a Supabase (PostgreSQL) database and shared, without your identity, with drivers within about 2 km. Without database keys, the app works on one phone and keeps records in memory only.

Changes appear instantly, then join a queue that is uploaded when there is internet.

- Several reports of the same bump or pothole within 15 m are shown as one pin.
- Traffic reports disappear after 1 hour. Each "still there" vote keeps them for another hour, up to 6 hours.

Two extras are built in but off until you set them up (see [docs/RELEASE.md](docs/RELEASE.md)):
- **Email accounts:** keep your records after a reinstall, with an emailed link or code instead of a password.
- **Traffic notifications:** also when the app is closed, after two drivers confirm a report. Phones follow map squares of about 3 km through Firebase, so their position is not sent to our database for this. For browsers, the database keeps those squares while notifications are on. Other drivers never see them.

To change the database, add a new numbered file to `supabase/migrations` instead of editing tables in the dashboard. Then the whole database can always be rebuilt from this repository.

### Security and privacy
The app is not trusted: every rule is enforced by the server, in `supabase/migrations`.

| Risk | Protection |
|---|---|
| Reading or changing someone else's records | Row Level Security: you can only touch your own rows |
| Pretending to be another user | The server fills in the owner; the app has no permission to set it |
| Tracking a driver through shared reports | Other drivers never receive the user id, speed or impact, and see only the day of a bump, not the time |
| Spam and mass downloading | Limits per user: 60 new records, 60 edits, 20 votes and 10 nearby searches per minute, plus daily limits |
| False or outdated reports | Drivers answer "Still there?". Three "gone" votes that outnumber "still there" hide a report |
| Keeping data forever | Traffic reports are deleted after 30 days; *Your data* in the road log erases everything at once |
| Bad or misleading data | The database checks every value and refuses hidden text characters |
| Stolen login or queue from the phone's files | Encrypted with `flutter_secure_storage`; Android backup is off |
| Listening on the network | https only |
| Leaking the admin key | The app refuses to connect with a secret/service key |

Known limits:
- Someone can still send a false report, or create several anonymous accounts. Turn on the CAPTCHA before a public release.
- Without an email address, records belong to an anonymous account on the phone. Uninstalling the app or clearing its data loses access to them.
- Place names you type are visible to nearby drivers, so don't enter private information.

---

## Getting started

### Requirements
- [Flutter](https://docs.flutter.dev/get-started/install) 3.47 or newer (Dart 3.13)
- An Android phone or emulator. Chrome on a computer works too, except bump detection: a PC has no motion sensor.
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

### Optional: online database
1. Create a project at [supabase.com](https://supabase.com).
2. In **SQL Editor**, run every file in `supabase/migrations`, in order of file name. (Or use the Supabase CLI: `supabase link`, then `supabase db push`.)
3. In **Authentication** settings, allow **anonymous sign-ins**.
4. Copy the project URL and the **publishable** key (never the secret or service_role key) into `keys.json`, next to the MapTiler key.
5. Run with `flutter run --dart-define-from-file=keys.json`.

### Tests
```bash
flutter test
```
Database security tests (they need [Node.js](https://nodejs.org), but no Supabase account):
```bash
cd supabase
npm install
npm test
```
GitHub runs both on every push (`.github/workflows/tests.yml`).

- Unit tests for the bump-detection maths and the report summary.
- Unit tests for the upload queue, place names and key checks.
- Widget tests for navigation and the report-traffic flow.

---

## Project structure

```
lib/
├── main.dart                     App entry point and theme
├── models/
│   └── road_incident.dart        Data model (type, time, place, position…)
├── services/
│   ├── incident_service.dart     List of records + upload queue (ChangeNotifier)
│   ├── incident_store.dart       What the service needs from a database
│   ├── supabase_store.dart       The real database (Supabase)
│   ├── location_service.dart     GPS, permissions, speed
│   ├── sensor_service.dart       Accelerometer + BumpDetector
│   └── export_service.dart       Report summary and share text
├── screens/                      The six screens
├── widgets/                      Reusable UI: glass cards, navigation bar, incident card…
└── utils/
    ├── app_theme.dart            Colors, spacing, theme, page transitions
    ├── app_constants.dart        Tunable values (thresholds, map settings)
    ├── cloud_config.dart         Database address and key checks
    ├── place_name.dart           Cleans typed place names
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
| `supabase_flutter` | Online database and anonymous sign-in |
| `flutter_secure_storage` | Encrypted storage for the login and upload queue |
| `uuid` | Unique record ids |
| `firebase_core` + `firebase_messaging` | Traffic notifications |
| `webview_flutter` | CAPTCHA before creating an account (phones) |
| `web` | CAPTCHA, notifications and email links in the browser |

---

## Limitations
- Bump detection needs a real phone; it was tuned from typical values and may need adjusting after road testing.
- An accelerometer can't reliably tell a pothole from a speed bump, so detections are saved as **Bump** and can be relabelled in the log.
- Without database keys, data is not saved between sessions.
- Map tiles need an internet connection.

## Credits
Map data © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors · Satellite imagery © [MapTiler](https://www.maptiler.com/copyright/).

Author: Mohamad Hammoud
