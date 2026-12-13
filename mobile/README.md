# Karipa mobile app

The Flutter app supports route planning, GPS activity recording, activity history, profile settings, and the weekly leaderboard. Planned routes use Valhalla; the app displays maps with OpenStreetMap tiles.

## Requirements

- Flutter SDK with Dart 3.3 or later
- Android Studio with an emulator, or a connected Android device
- A running Karipa API and configured database; see the [project setup](../README.md#setup)

## Run on Android

From the repository root:

```powershell
Set-Location mobile
flutter pub get
flutter devices
flutter run
```

With no `API_BASE_URL`, the app checks its saved backend first. If it has no healthy saved host, it checks the Wi-Fi subnet on port `3000`, the default HTTPS discovery Worker, and the platform's local development address in parallel. An explicit `API_BASE_URL` overrides discovery. You can pass the origin with or without `/api`. An empty `API_DISCOVERY_URL` disables the Worker source.

After a successful sign-in, the app remembers the session on the device and restores it at startup. Sign out from the profile screen to clear the saved session. A session may require signing in again if its server-issued token expires or is revoked.

For automatic discovery on a physical device, connect it and the development computer to the same Wi-Fi subnet and allow incoming connections on port `3000` on the computer's firewall. Automatic Android development builds permit HTTP for LAN access. Credentials and bearer tokens sent over HTTP are visible to the network, so use LAN discovery on trusted development networks. For an explicit HTTP override in an Android release build, use:

```powershell
flutter build apk --release --no-pub --dart-define=API_BASE_URL=http://192.168.1.25:3000 --dart-define=ALLOW_HTTP=true
```

On iOS, allow local network access when prompted. See the [physical phone connectivity report and test checklist](../docs/physical-phone-connectivity.txt) for the previous manual setup and USB-disconnected checks.

### Outdoor testing with automatic Cloudflare Quick Tunnel discovery

Configure and deploy the stable `workers.dev` discovery Worker once by following [the tunnel discovery setup](../backend/tunnel-discovery/README.md). Set the Worker endpoint and its publish secret in `backend/.env`. Install `cloudflared` on Windows if needed:

```powershell
winget install --id Cloudflare.cloudflared --exact
```

From `backend/`, start both the API and tunnel together:

```powershell
npm run dev
```

The terminal prints the generated public URL and tunnel status. The backend also saves the current origin to the ignored `backend/.tunnel-url` file and publishes it to the Worker. The computer, backend, and tunnel must remain running during testing. The tunnel exposes the Express API only; do not expose PostgreSQL or Valhalla.

Build an APK once with the stable discovery endpoint:

```powershell
Set-Location C:\PathCraft\mobile
flutter build apk --release --dart-define=API_DISCOVERY_URL=https://<worker-name>.<workers-subdomain>.workers.dev/api/tunnel
```

Install it on the phone:

```powershell
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

Restarting `npm run dev` generates a new Quick Tunnel hostname and publishes it to the shared Worker. The same installed APK can discover the new hostname. The Worker requires a Cloudflare account. For production, configure `API_BASE_URL` with the deployed HTTPS API.

## Validate changes

From `mobile/`:

```powershell
flutter analyze
flutter test --dart-define=API_BASE_URL=http://localhost:3000 --dart-define=API_DISCOVERY_URL=
flutter test test/api_config_discovery_test.dart test/backend_discovery_test.dart test/auth_service_login_test.dart
```

For frontend development conventions and UI validation guidance, see [docs/frontend-development.md](../docs/frontend-development.md). The `ai/` Python service is a legacy scorer and is not required to run the app.
