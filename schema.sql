CREATE TABLE IF NOT EXISTS license_keys (
  id BIGSERIAL PRIMARY KEY,
  key_hash CHAR(64) UNIQUE NOT NULL,
  label TEXT NOT NULL DEFAULT 'SACRED key',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  expires_at TIMESTAMPTZ,
  revoked_at TIMESTAMPTZ,
  max_devices INTEGER NOT NULL DEFAULT 1 CHECK (max_devices BETWEEN 1 AND 20),
  devices TEXT[] NOT NULL DEFAULT '{}',
  last_used_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS license_keys_created_at_idx ON license_keys(created_at DESC);
