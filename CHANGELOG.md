# SACRED v1.7

- Removed the separate task completion buttons.
- Clicking OPEN opens the Telegram or YouTube destination and automatically records that task as user-attested.
- Added task-session restoration and a server task-status endpoint.
- Task counter and completion states now update from server-confirmed task state.
- Fixed CAPTCHA tile generation so every visible target symbol is included in the server answer and distractors never accidentally match the target.
- Improved key-generation validation and actionable database error reporting.
- Added additive database migrations for license activation, device binding, expiry, revocation, and last-used fields.
- Preserved the existing admin dashboard, key verification API, CAPTCHA flow, styling, configuration, and supplied Lua client.

## v1.9.0
- Added one-tap GET KEY flow with the device identifier embedded in the portal URL fragment.
- Added stable local device ID persistence when executor file APIs are available; account ID fallback remains stable across re-execution.
- Added encrypted-at-rest key recovery by device, so the same unexpired key is restored instead of generating a replacement.
- Added server-enforced 10-second wait between opening a community task and marking it complete.
- Kept the admin panel navigation label visible on mobile.
- Added automatic database migration for the encrypted key column.

## 2.0.0
- Set admin login to `admin` / `joshua` in `config.json`.
- Added permanent single-key deletion from PostgreSQL.
- Added confirmed delete-all operation using `TRUNCATE ... RESTART IDENTITY` on `license_keys`.
- Preserved revoke as a separate reversible inventory action.

## v2.0.1
- Delete All now permanently clears both `license_keys` and `banned_devices` in one database transaction.
- The Delete All action reports how many keys and device bans were removed and resets the key ID sequence.
- Deleting one key also clears a device-ban record linked to that key's device hash.
- Updated confirmation dialogs to explain the device-unban behavior.

## v2.0.2
- Simplified community-task instructions; no Telegram or YouTube sign-in is requested.
- Changed Lua button label to `GET KEY` and removed device-linking wording from visible status text.
- Kept device identification in the portal URL for existing key recovery and validation.
