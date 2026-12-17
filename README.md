# SACRED Roblox Key System v1.8

Independent Node.js + PostgreSQL key portal with automatic task completion on OPEN clicks, a server-validated visual CAPTCHA, one-device binding, 24-hour activation expiry, and admin controls. The supplied Lua client is retained and its key verification calls use the portal API.

## Requirements
- Node.js 20+
- PostgreSQL
- Render or another persistent Node.js host

## Deploy
1. Upload this folder to a private Git repository.
2. Create a Web Service on Render. Build command: `npm install`; start command: `npm start`.
3. Open `config.json` and paste your PostgreSQL connection URL into `database.url`. Admin credentials, session secret, port, and public site settings are already configured there. Keep this file private because it contains secrets.
4. Deploy. Confirm `/api/health` returns `ok: true`.
5. Update `config.json` with the public site title and social URLs. The supplied values are your Telegram and YouTube links.
6. Open the website and follow the automatic task completion on OPEN clicks, visual CAPTCHA, and device-ID step.

## Device identifier limitation
The Lua client attempts the executor-provided `gethwid()` or `get_hwid()` function. If neither exists, it falls back to `ROBLOX:UserId:PlaceId`. Roblox does not expose a physical hardware ID to ordinary Luau. The fallback is an account/place identifier, not a hardware fingerprint. A client-supplied identifier can be spoofed by a modified client; use server-authoritative entitlement checks for game-owned assets and permissions.

## Task verification limitation
The Telegram and YouTube OPEN links open their configured destinations in a new tab and start a server-timed completion flow. No Telegram or Google sign-in/OAuth is required; the site records that the visitor opened each task link, not verified membership or subscription.

## Security
- Keys are random and only SHA-256 hashes are stored.
- The 24-hour timer starts on first successful `/api/keys/verify` activation.
- Key/device checks, CAPTCHA answers, expiry, revocation, and device bans are server-side.
- CAPTCHA challenges expire after three minutes and are single-use. Rate limits are per process/IP; deploy behind HTTPS and a trusted proxy. For multi-instance deployments, move rate-limit/session state to Redis.
- Admin sessions are in-memory and expire after eight hours.
- CAPTCHA is an original lightweight challenge, not Google reCAPTCHA and not a guarantee against sophisticated automation.

## API
- `GET /api/health`
- `GET /api/public/config`
- `POST /api/tasks/start`
- `GET /api/tasks/status?session=...`
- `POST /api/tasks/complete` `{session,task}`
- `GET /api/captcha/challenge?session=...`
- `POST /api/captcha/verify` `{session,challenge,selected}`
- `POST /api/keys/generate` `{session,device}`
- `POST /api/keys/verify` `{key,device}`
- `POST /api/keys/status` `{key,device}`
- Admin: `/api/admin/login`, `/api/admin/overview`, `/api/admin/keys`, `/api/admin/keys/:id/revoke`, `/api/admin/devices/ban`, `/api/admin/config`

## Configuration
All runtime settings are read from `config.json`; no `.env` file or environment variables are required. The file includes the database URL, admin credentials, session secret, server host/port, and public website settings. Keep the config private and never publish it in a public repository. The supplied package includes a generated admin username/password; change them before production. The PostgreSQL URL is intentionally left as a required value because no database credentials were supplied. The portal's 24-hour duration is enforced server-side.

## Lua client
`robrob.lua` is the supplied compatible client retained in this release; its existing `/api/keys/verify` and `/api/keys/status` payloads already match this backend. It uses `gethwid()`/`get_hwid()` when available, then the documented Roblox account/place fallback. Set `KEY_API` to your deployed `/api/keys/verify` endpoint if your Render URL changes. The backend status endpoint is `/api/keys/status`.

## v1.7 fixes
- Removed the separate task-completion buttons. Clicking OPEN opens the configured external link and records that task automatically.
- Task completion is restored from the active server session after page reload; the session ID is kept in `sessionStorage`.
- The task counter is updated from the server response, and duplicate clicks are ignored.
- Added a task-session status endpoint.
- Key generation now reports actionable database/schema errors in server logs and user-facing responses rather than hiding every failure behind a generic message.
- Startup applies additive migrations for the license columns used by key generation and activation.

## Test checklist
1. Set valid deployment environment variables and verify `/api/health`.
2. Open both task links and acknowledge completion.
3. Complete visual CAPTCHA; test wrong selection and refresh.
4. Generate a key with a device ID.
5. Verify from the same ID; verify a different ID is rejected.
6. Revoke in admin and confirm verification fails.
7. Confirm first activation sets expiry to 24 hours from server time.


## Validation performed for this package
Node syntax checks passed for `server.js` and `public/app.js`. Static integration assertions passed for both OPEN links, removed completion buttons, session restoration, CAPTCHA answer generation, and configured channel URLs. A live PostgreSQL key-creation/activation test was not possible in this packaging environment because no deployment database credentials or PostgreSQL service were provided; run the checklist after deployment.


## v1.8 no-env update
- Removed dotenv and `.env.example`.
- Runtime settings now load from `config.json`.
- Admin username/password and session secret are preconfigured with generated values.
- Database URL must be supplied once in `config.json` because the original upload did not contain database credentials.
- Render configuration no longer declares environment variables.


## Lua loader v1.8.2
The included Lua loader keeps the existing `https://sacred-roblox.onrender.com` API and portal URLs. If the Render service hostname changes, update `KEY_API` and `KEY_PORTAL` in the Lua file to match the deployed service.

## v1.9.0 key flow
The Lua loader's **GET KEY** button opens the portal with its device identifier prefilled through the URL fragment. The portal first attempts to restore the device's existing unexpired key. New keys are encrypted in the database using the configured session secret so they can be recovered without changing the key. The 24-hour expiry still begins at first successful Lua activation. Community task completion now has a server-enforced 10-second wait after opening each link. The admin panel link remains visible in the mobile sidebar.

Existing keys created before v1.9.0 do not have encrypted key material stored server-side and therefore cannot be recovered by the portal. A key already saved in the Lua executor's local key file can still be used until it expires.


## v2.0.0 admin updates

- Admin username: `admin`
- Admin password: `joshua`
- The admin key inventory now supports permanent deletion of an individual key.
- **DELETE ALL KEYS** permanently removes every row from `license_keys` and resets its generated ID counter.
- Revoking remains available as a non-destructive alternative.
- The delete-all operation does not remove `banned_devices` or change website configuration.

Keep `config.json` private. It contains the PostgreSQL connection string and server secrets. The requested admin password is intentionally configured there; change it before exposing the service publicly because `joshua` is a weak password.


### Admin deletion behavior (v2.0.1)

- **Delete one key:** permanently removes that key and removes any `banned_devices` row linked to its device hash.
- **Delete All:** atomically truncates both `license_keys` and `banned_devices`, resetting the key ID sequence. Previously blocked devices can then request a new key. This action is permanent.
