# SACRED ROBLOX Key System

Private Node.js + PostgreSQL key portal for a Roblox experience or tool you own. Includes admin key generation, expiry, device caps, inventory, revocation, and Lua-side verification. The Lua file is based on the previous v3.1 touch-fix build and adds a server-side key gate.

## Requirements
- Node.js 20+
- PostgreSQL with SSL support
- Render Web Service (or another Node host)

## Deploy
1. Rotate the PostgreSQL password that was exposed in chat. Create a fresh connection string.
2. Push this folder to a private Git repository.
3. Create a Render Web Service from the repository. Build command: `npm install`; Start command: `npm start`.
4. Add Render environment variables:
   - `DATABASE_URL`: the new PostgreSQL connection string, including `sslmode=require`.
   - `ADMIN_TOKEN`: a long random secret (at least 32 random bytes).
   - `NODE_VERSION`: `20` or newer.
5. Deploy. The server creates the `license_keys` table on startup. `schema.sql` is also provided for manual setup.
6. Open `https://sacred-roblox.onrender.com/`, enter the `ADMIN_TOKEN`, and generate a key.
7. Load `sacred-roblox-v3.2-key.lua` in your permitted test environment. It asks for a key once and stores it locally when the executor supports file APIs.

## API
- `GET /api/health` — health check.
- `POST /api/keys/generate` — admin-only; JSON `{ "days": 30, "maxDevices": 1, "label": "SACRED ROBLOX" }`.
- `GET /api/keys` — admin-only inventory.
- `POST /api/keys/:id/revoke` — admin-only revocation.
- `POST /api/keys/verify` — JSON `{ "key": "SACRED-...", "device": "..." }`.

Admin endpoints require `Authorization: Bearer <ADMIN_TOKEN>`. Only a SHA-256 hash of each key is stored; the plaintext is returned only when generated. Keep `ADMIN_TOKEN` and `DATABASE_URL` out of the public folder and Lua file.

## Important notes
- The Lua-side device identifier currently binds to Roblox account UserId + PlaceId. It is an account/place limit, not a hardware fingerprint.
- Executor HTTP support is required. Test the endpoint and executor request implementation in your own experience before release.
- A client-side key check can be patched by a determined client. For valuable game entitlements, enforce permissions in your own Roblox server scripts as well; never trust the client as the authority.
- Render free services may sleep; the first verification after idle can take longer.


## Updated public portal
- Public landing page offers Free Access and Paid Access links to https://t.me/sacredbs.
- Admin dashboard is hidden behind a sign-in screen. Use the `ADMIN_TOKEN` environment variable as the admin password.
- After sign-in, the token is kept in browser session storage for the current tab session.
- This package is a standalone key-management portal. It does not include or modify any Roblox gameplay/cheat Lua integration.
