# Daily Tracker – notes for Claude

Personal, single-user app for daily weight, steps and a fasting timer. No login, no backend.
Two clients sharing one SQLite schema (`schema.sql`, `PRAGMA user_version`):
- Web PWA at the repo root, hosted on GitHub Pages from `main` / root.
- Android app in `mobile/` (Flutter 3.50.3), built and released by `.github/workflows/android.yml`; download page in `download/`.
See README.md for the user-facing docs.

## Stack
- Plain HTML/CSS/ES modules. No build step, no framework, no npm runtime deps.
- SQLite in the browser via sql.js 1.17.0 (`vendor/`). The whole DB file is saved to IndexedDB after every write.
- `sw.js` caches the app shell (stale-while-revalidate).

## Where things live
- `js/db.js`: the **only** data layer. Schema migrations (`MIGRATIONS`, tracked with `PRAGMA user_version`), queries, import/export. The UI must not run SQL directly. This module is the seam for a future server/API.
- `js/app.js`: UI (Today / Fast / History / Settings views, bottom sheets, 1 s timer tick).
- `js/charts.js`: dependency-free SVG line/bar/sparkline charts.
- `schema.sql`: reference copy of the SQLite schema + a PostgreSQL version for migration.

## Android app (mobile/)
- `lib/data/db.dart`: sqflite data layer + migrations (must match js/db.js), `lib/state.dart`: ChangeNotifier holding all data, `lib/services/`: Health Connect (`health` 14), notifications, platform channel. UI in `lib/screens/` and `lib/ui/` (charts are CustomPainter, no chart package).
- Imports use `package:material_ui/material_ui.dart` (Flutter 3.50 template), not `flutter/material.dart`.
- `MainActivity` must stay a `FlutterFragmentActivity` (Health Connect permission dialog); it also implements the `daily_tracker/platform` channel (time zone, save/open file via the system picker).
- compileSdk 37 / minSdk 26 are required by the health plugin.
- The container can't download Flutter/Gradle. Push and read results from CI: `git fetch origin ci-logs` has `analyze.log`, `build.log`, `status.txt`.

## Rules
- Never edit a shipped migration; append a new one in BOTH `js/db.js` and `mobile/lib/data/db.dart`, and update `schema.sql`.
- Weight is stored in kg; lb is display-only. Dates are local `YYYY-MM-DD`, timestamps ISO-8601 UTC.
- Adding/renaming a file: add it to `SHELL` in `sw.js` and bump `VERSION`.
- Use the `LOCALE` constant for date/number formatting (UI is English).
- Keep user data on the device. Don't add analytics or network calls for data.

## Run / test
`python3 -m http.server 8000` then open http://localhost:8000 (a phone-sized viewport is the target).
