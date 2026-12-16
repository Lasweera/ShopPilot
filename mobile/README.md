# ShopPilot - Flutter App

## Setup

```bash
flutter pub get
```

`lib/core/api/api_config.dart` currently points at the deployed backend:
`https://your-server.example.com/api/v1`. This is a real, reachable
HTTPS URL, so a built APK works on any network — no LAN/ngrok caveats.

> **Render free/hobby tier spins down when idle.** The first request
> after a period of inactivity can take 20-40+ seconds while the
> instance wakes up. `ApiClient`'s request timeout is set to 45s to
> tolerate this (see the comment in `api_client.dart`) - a shorter
> timeout would misread a slow-but-working cold start as "offline" and
> silently fall back to cache. If you upgrade to an always-on Render
> plan (or another host that doesn't sleep), you can safely bring that
> timeout back down.

If you ever need to point at a local backend instead (day-to-day dev,
not for the client build):
- Android emulator: `http://10.0.2.2:3000/api/v1`
- iOS simulator: `http://localhost:3000/api/v1`
- Physical device on your LAN: `http://192.168.x.x:3000/api/v1`

Whichever URL you use, you must rebuild the APK after changing
`baseUrl` - editing the source doesn't affect an already-built APK file.

### iOS only - one manual step

The Settings/Register logo pickers use `image_picker`, which needs a usage
description in `ios/Runner/Info.plist` (add after running `flutter create .`):

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>ShopPilot needs access to your photos to set a profile or business logo.</string>
```

## Run

```bash
flutter run
```

## What's in this build

- Full offline support: browse cached items/inventory, ring up sales,
  add items/suppliers/inventory/purchases with no connection - all queued
  and auto-synced on reconnect (Sync Status screen shows pending/failed items)
- Offline login: after one successful online login, the same device can
  log back in with no connection (securely hashed local credential check)
- Configurable branding: optional business logo at registration, editable
  later in Settings; shown in the drawer and (once cached on-device) on
  the login screen for a personalized "Welcome back" for that shop's device
- Settings: edit name/photo, change password, delete own account
- Staff management: invite (real email sent), change role, activate/
  deactivate, and now delete
- Security: rate-limited login, image upload validation, secure on-device
  credential storage, fixed 401 handling (login failures no longer trigger
  a false "session expired" loop)

## Known gaps

- No refresh tokens
- Offline queue isn't yet scoped per-business in local storage - the
  logout flow warns if unsynced data is present rather than solving this
  with full multi-tenant local DB scoping
- No automated tests
