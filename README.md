# Karipa

Karipa is an Android app for planning and recording outdoor activities. It supports walking, jogging, running, and cycling, with route planning powered by OpenRouteService (ORS), optional Valhalla support, and OpenStreetMap.

## Features

- Plan routes from an activity type, target distance, and route preferences
- Register, sign in, verify email, and manage a profile
- Record activities with or without a planned route
- Review saved activities and view activity history
- Compare distance on the weekly leaderboard
- Choose metric or imperial units and light or dark appearance

Routes are verified against the configured routing provider before they are returned. OpenRouteService (ORS) always generates primary routes; optional Valhalla runs concurrently to add preference-costed alternatives. ORS supplies additional alternatives when supporting routes are unavailable. Groq is optional and is used only for preference interpretation and route-ranking assistance; routing geometry and distance always come from a routing provider.

## Project structure

| Directory | Purpose |
| --- | --- |
| `mobile/` | Flutter Android application |
| `backend/` | Express and TypeScript API |
| `backend/prisma/` | PostgreSQL/PostGIS schema and migrations |
| `docs/` | Database and frontend setup guides |

## Requirements

- Git
- Node.js 20 or later
- Flutter SDK with Dart 3.3 or later
- PostgreSQL 16 with PostGIS
- Android Studio or a connected Android device
- An OpenRouteService API key
- Optionally, a reachable Valhalla server for supporting alternatives

## Quick start

### 1. Set up PostgreSQL

Create a local PostgreSQL 16 database with PostGIS enabled. Follow [the database setup guide](docs/database-setup.md).

### 2. Configure and start the API

```powershell
Copy-Item backend\.env.example backend\.env
```

Edit `backend/.env` with at least:

- `DATABASE_URL` and `DIRECT_URL`
- `JWT_SECRET`
- `LOCATION_DATA_ENCRYPTION_KEY`
- `ORS_API_KEY` for primary routing; optionally `VALHALLA_BASE_URL` for supporting routes

Then run:

```powershell
Set-Location backend
npm install
npx prisma generate
npx prisma migrate dev
npm run dev
```

Then check:

- `http://localhost:3000/api/health`
- `http://localhost:3000/api/health/database`

Set `ORS_API_KEY` in `backend/.env`. `ORS_BASE_URL` defaults to `https://api.openrouteservice.org` and can point to another ORS API root. No provider selector is needed. The server validates the key's presence and routing URL schemes at startup; this does not check live credentials or network availability.

ORS requests GeoJSON with `foot-walking` for walking, jogging, and running, or `cycling-regular` for cycling. Loops start with four distinct native round-trip seeds; one bounded calibration or new-seed pass follows when needed. Out-and-back routes are trimmed at half the requested distance and mirrored only after ORS confirms the return path. Their distances come from the trimmed geometry and durations are estimates. Supplementary directional routes can fill a sparse pool, with any loop preference relaxation included in the explanation. Routing cooldowns honor `Retry-After`; unavailable primary services cannot guarantee three distinct routes.

`VALHALLA_BASE_URL` is optional. When configured, four supporting requests run concurrently with ORS, with a shared 3.8-second deadline and no retries. Valhalla errors, rate limits, timeouts, and unusable results leave ORS generation running. Both engines' candidates are validated, deduplicated by geometry overlap, and checked for retraced loop spurs. Preferred accuracy is the smaller of 0.30 km or 4% of the target; wider alternatives are labeled if fewer than three accurate paths are available.

When enabled, Groq compares the full validated candidate pool against the selected switches, raw notes, distance target, and geometry quality. It returns `rankedIds`, comparative `routeReasons`, and `overallInsight`; the API labels these results `rankingSource: "groq"`. Comparison has a shared 4.5-second budget including one retry after 200 ms for transient network or server errors. Invalid IDs, invalid explanations, or non-loop routes ordered ahead of valid loops when loops are preferred trigger deterministic fallback. Deterministic scores run only on fallback. The legacy numeric `score` is 0 for Groq results because Groq supplies an order rather than a suitability score; use `rank` and `rankingSource` to interpret recommendations. Applied routing costs indicate preferences, not verified sidewalk, road, or terrain guarantees. ORS walking and cycling profiles do not support `highways` avoidance; hill preferences use supported steps avoidance and cycling gradient weighting.

Groq is optional. Set `GROQ_API_KEY` to enable it. Leave it unset to use provider routing with deterministic ranking. `GROQ_ENABLED` and `AI_ROUTE_RANKING_ENABLED` default to enabled; setting either to `false` disables Groq comparison. SMTP settings are required for registration and password recovery email delivery. Configure `PASSWORD_RECOVERY_SECRET` for recovery; see [password recovery setup and verification](docs/password-recovery.md).

For Cloudflare Quick Tunnel and automatic mobile discovery, see [the tunnel setup guide](backend/tunnel-discovery/README.md).

### 3. Run the mobile app

```powershell
Set-Location ..\mobile
flutter pub get
flutter devices
flutter run
```

The app automatically checks for a Karipa backend on the same Wi-Fi subnet or through the shared tunnel Worker. It also checks `http://10.0.2.2:3000/api` on Android for local emulator development. To force a specific backend, set `API_BASE_URL`:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.25:3000
```

See [the mobile setup guide](mobile/README.md) for tunnel discovery, release builds, and additional testing instructions.

## Validation

Run backend checks:

```powershell
Set-Location backend
npm test
npm run build
```

Run mobile checks:

```powershell
Set-Location mobile
flutter analyze
flutter test
```
