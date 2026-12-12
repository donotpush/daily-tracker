# Daily Tracker

A small phone app for daily **weight**, **steps** and a **fasting timer**. It comes in two versions that share one database format:

- **Android app** (Flutter, `mobile/`): reads steps automatically from Health Connect and sends a notification when a fast reaches its goal. Download: **https://donotpush.github.io/daily-tracker/download/**
- **Web app** (this folder): installable PWA, steps entered by hand. **https://donotpush.github.io/daily-tracker/**

A `.sqlite` file exported from one opens in the other.

## Android app

- Built by GitHub Actions (`.github/workflows/android.yml`) on every push that touches `mobile/`. The signed APK is published as a GitHub Release, and the download page links to the newest one.
- Signing uses two repository secrets: `ANDROID_KEYSTORE_BASE64` (the keystore, base64) and `ANDROID_KEYSTORE_PASSWORD`. Keep a copy of the keystore: Android only installs updates signed with the same key. Without the secrets, CI still builds (debug-signed) but doesn't publish.
- Steps: the app reads daily totals from Health Connect (last 30 days) when it opens and on pull-to-refresh. A day you enter or edit by hand is never overwritten by a sync.
- The last CI run's `flutter analyze` and build output are pushed to the `ci-logs` branch.

The rest of this README covers the web app.

## Web app
It's a Progressive Web App (PWA): plain HTML/CSS/JS, no build step, no account, works offline.

Data lives in a real **SQLite database file** on the phone (via [sql.js](https://sql.js.org)).
You can export that `.sqlite` file at any time and open it in any SQLite tool or migrate it to Postgres/MySQL.

## What's in it

| Screen   | What it does |
|----------|--------------|
| Today    | Live fasting timer, latest weight with 7-day change and 30-day trend, today's steps vs goal, last-7-days summary |
| Fast     | Big progress ring, presets (12–48 h, 16:8, 18:6, OMAD…) or custom goal, edit the start time if you forgot to press start, add past fasts, recent fasts with goal hit/miss |
| History  | Weight / Steps / Fasts charts for 7D, 30D, 90D, 1Y, All, with stats; tap any entry to edit or delete, and add back-dated entries |
| Settings | kg / lb, step goal, default fasting goal, export `.sqlite`, export CSV per table, restore from a `.sqlite` file |

The fasting timer stores only the start time, so it keeps counting when the app is closed or the phone restarts.

## Install it on your phone

A PWA must be served over **HTTPS** to be installable and to work offline. Any static host works; pick one:

- **Netlify Drop** (fastest): go to https://app.netlify.com/drop on a computer and drag the `daily-tracker` folder onto the page. You get an `https://….netlify.app` URL.
- **GitHub Pages**: push this folder to a repo → Settings → Pages → deploy from branch `main`, folder `/` (root).
- **Cloudflare Pages**: create a project and upload the folder.

Then on the phone, open the URL:

- **iPhone (Safari)**: Share button → **Add to Home Screen**.
- **Android (Chrome)**: ⋮ menu → **Install app** (or *Add to Home screen*).

Open it from the home-screen icon from then on. It runs full-screen and offline.

> The hosted site only serves the app's code. Your data never leaves the phone.
> Anyone with the URL gets their own empty copy of the app, not your data.

## Keeping your data safe

- The database is saved to the phone's browser storage (IndexedDB) after every change, and the app asks the browser to make that storage persistent.
- On iPhone, use the home-screen app, not a Safari tab: Safari can clear data for sites you haven't visited in 7 days, but home-screen apps are exempt.
- Deleting the home-screen app, or clearing website data in browser settings, deletes the data. **Use Settings → Export database regularly** (Settings shows when you last did). On iPhone it opens the share sheet so you can save to Files/iCloud Drive.
- *Restore from .sqlite file* replaces everything with a previous export. The data you had before the restore is kept as a hidden backup in IndexedDB (`tracker.before-import.sqlite`).

## Steps

Web apps can't read the phone's step counter (Apple Health / Health Connect have no web API), so you enter steps yourself: copy the day's total from your health app. Entering it again for the same day overwrites it. Quick-add buttons help if you're adding walks as you go.

## Data model

See `schema.sql`. Four tables: `weight_entries` (one per day), `step_entries` (one per day), `fasts` (start/end/goal, at most one running), `settings` (key/value).
Dates are local `YYYY-MM-DD`; timestamps are ISO-8601 UTC. Weight is always stored in kg; lb is display only.
The schema version is SQLite's `PRAGMA user_version`; migrations live in the `MIGRATIONS` array in `js/db.js`. To change the schema, append a migration rather than editing one that has shipped. The app upgrades the file on next launch, and it upgrades older files you restore too.

## Migrating to a "real" database later

1. **Export** the `.sqlite` file (or the three CSVs) from Settings.
2. Pick one of these:
   - **Postgres via pgloader**: `pgloader daily-tracker-2026-12-12.sqlite postgresql://user@host/dbname` copies the tables and data.
   - **Postgres via CSV**: create the tables from the commented PostgreSQL section in `schema.sql` (it has nullable `user_id` columns ready for multi-user), then `\copy` the CSVs.
   - **Stay on SQLite** on a server (e.g. behind a small API, or Turso/LiteFS); the file is already the right format.
3. **Point the app at it**: every read and write goes through `js/db.js`. Re-implement those exported functions as `fetch()` calls to your API (keeping the same names and return shapes) and the UI doesn't change. The UI calls them synchronously for reads today, so when you switch to network calls make the reads `async` and add `await` in `app.js`. It's a mechanical change.

## Project layout

```
index.html            app shell and screens
css/app.css           styles (light and dark follow the phone's setting)
js/app.js             UI: screens, sheets, timer
js/db.js              data layer: SQLite, migrations, save, import/export
js/charts.js          small SVG charts, no dependencies
sw.js                 service worker (offline cache)
manifest.webmanifest  install metadata and icons
vendor/               sql.js 1.17.0 (SQLite compiled to WebAssembly, MIT)
schema.sql            schema reference + PostgreSQL version
```

## Run locally

```
cd daily-tracker
python3 -m http.server 8000
# open http://localhost:8000
```

(To test on the phone over your Wi-Fi you need HTTPS for install/offline; use one of the hosts above, or a tunnel like `npx localtunnel --port 8000`.)

## Updating the app

Edit the files and re-deploy. The service worker serves the cached version instantly and fetches the new files in the background, so changes appear on the **next** launch. If you add or rename files, add them to `SHELL` in `sw.js` and bump `VERSION`.
