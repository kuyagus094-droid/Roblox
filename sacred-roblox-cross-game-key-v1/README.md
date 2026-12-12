# SACRED ROBLOX Key System v1.4

Node.js + PostgreSQL license backend and the supplied SACRED Roblox Lua client with an **ACCOUNT** tab showing key status, license label, expiration timestamp (UTC), and remaining time.

## Requirements

- Node.js 20+
- PostgreSQL
- A host that supports a persistent Node.js web service (Render is supported)

## Deploy

1. Create a new private Git repository and upload this folder.
2. Create a Render Web Service from that repository.
3. Build command: `npm install`
4. Start command: `npm start`
5. Add these environment variables in the hosting dashboard:
   - `DATABASE_URL`: PostgreSQL connection string. For hosted PostgreSQL, use SSL as required by the provider (often `?sslmode=require`).
   - `ADMIN_USERNAME`: private admin username.
   - `ADMIN_PASSWORD`: long, unique password.
   - `NODE_VERSION`: `20`
6. Deploy and wait for `/api/health` to return `ok: true`.
7. Open the service root URL, sign in, and generate a license key.
8. Load `SACRED_Roblox_v3.6.2_key-expiry.lua` in your permitted test environment.

The server creates the `license_keys` table and index on startup. `schema.sql` is included for manual database setup if desired.

## Key expiration display

- The Lua client verifies the key with `POST /api/keys/verify`.
- A successful verification response includes `label`, `expiresAt`, and `remainingSeconds`.
- The Lua menu's ACCOUNT tab displays the expiration details and refreshes from `POST /api/keys/status` every 60 seconds.
- The status endpoint confirms the key is still active, not revoked/expired, and already registered to the same account/place device identifier.
- Expiration is enforced by the backend, not by the displayed countdown. The client display is informational.

## API

- `GET /api/health` — database health.
- `POST /api/admin/login` — returns an 8-hour admin session.
- `POST /api/keys/generate` — admin-only; `{ "days": 30, "maxDevices": 1, "label": "SACRED ROBLOX" }`.
- `GET /api/keys` — admin-only key inventory.
- `POST /api/keys/:id/revoke` — admin-only revocation.
- `POST /api/keys/verify` — `{ "key": "SACRED-...", "device": "userId:placeId" }`; registers the device if capacity allows.
- `POST /api/keys/status` — same request shape; returns status only if the device is registered.

## Security notes

- Only a SHA-256 hash of each generated key is stored. The plaintext key is shown once at generation.
- Never put `DATABASE_URL`, admin credentials, or database passwords in Lua, HTML, JavaScript, or a public repository.
- A PostgreSQL password previously exposed in chat should be rotated before deployment. Use the new value only in the host's secret environment settings.
- The device identifier is Roblox account UserId + PlaceId, not a hardware fingerprint.
- Client-side checks can be modified by a determined client. For actual game entitlements, enforce permissions in server-authoritative Roblox server scripts too.
- This package has not been live-tested against your Render service, PostgreSQL instance, or Android executor. Test health, login, key generation, verification, status refresh, expiry, and revocation before release.


## Cross-game key binding

The v3.6.2 client now sends the Roblox account `UserId` as its license identity.
It no longer includes `game.PlaceId`, so the same account can verify the same
license across the Roblox experiences you own without registering once per game.

This is account binding, not physical-device binding. Roblox Luau does not expose
a reliable universal hardware identifier. A different Roblox account has a
different identity and must be licensed separately. Keep the verification API
under your control and only distribute the client in experiences you own or are
authorized to manage.

On startup, the backend migrates legacy `UserId:PlaceId` entries to `UserId` and
collapses duplicates. Existing keys, expiry dates, and revocation state remain
intact. Back up PostgreSQL before deploying the update.
