# Daily Tracker – notes for Claude

Personal, single-user PWA for daily weight, steps and a fasting timer. No login, no backend.
Hosted on GitHub Pages from `main` / root. See README.md for the user-facing docs.

## Stack
- Plain HTML/CSS/ES modules. No build step, no framework, no npm runtime deps.
- SQLite in the browser via sql.js 1.17.0 (`vendor/`). The whole DB file is saved to IndexedDB after every write.
- `sw.js` caches the app shell (stale-while-revalidate).

## Where things live
- `js/db.js`: the **only** data layer. Schema migrations (`MIGRATIONS`, tracked with `PRAGMA user_version`), queries, import/export. The UI must not run SQL directly. This module is the seam for a future server/API.
- `js/app.js`: UI (Today / Fast / History / Settings views, bottom sheets, 1 s timer tick).
- `js/charts.js`: dependency-free SVG line/bar/sparkline charts.
- `schema.sql`: reference copy of the SQLite schema + a PostgreSQL version for migration.

## Rules
- Never edit a shipped migration; append a new one to `MIGRATIONS` and update `schema.sql`.
- Weight is stored in kg; lb is display-only. Dates are local `YYYY-MM-DD`, timestamps ISO-8601 UTC.
- Adding/renaming a file: add it to `SHELL` in `sw.js` and bump `VERSION`.
- Use the `LOCALE` constant for date/number formatting (UI is English).
- Keep user data on the device. Don't add analytics or network calls for data.

## Run / test
`python3 -m http.server 8000` then open http://localhost:8000 (a phone-sized viewport is the target).
