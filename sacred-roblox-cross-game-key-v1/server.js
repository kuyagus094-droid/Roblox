import 'dotenv/config';
import express from 'express';
import helmet from 'helmet';
import pg from 'pg';
import crypto from 'node:crypto';

const { Pool } = pg;
const app = express();
const PORT = Number(process.env.PORT || 3000);
const ADMIN_USERNAME = process.env.ADMIN_USERNAME || '';
const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD || '';
const DATABASE_URL = process.env.DATABASE_URL || '';
const pool = new Pool({
  connectionString: DATABASE_URL,
  ssl: DATABASE_URL.includes('sslmode=require') ? { rejectUnauthorized: false } : undefined,
  max: 5,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 10000
});
const sessions = new Map();
const SESSION_MS = 8 * 60 * 60 * 1000;
const hash = value => crypto.createHash('sha256').update(value).digest('hex');
const makeKey = () => `SACRED-${crypto.randomBytes(4).toString('hex').toUpperCase()}-${crypto.randomBytes(4).toString('hex').toUpperCase()}-${crypto.randomBytes(4).toString('hex').toUpperCase()}`;
const safeEqual = (a, b) => {
  const aa = Buffer.from(String(a));
  const bb = Buffer.from(String(b));
  return aa.length === bb.length && crypto.timingSafeEqual(aa, bb);
};

app.disable('x-powered-by');
app.use(helmet({
  contentSecurityPolicy: {
    directives: {
      defaultSrc: ["'self'"], scriptSrc: ["'self'"],
      styleSrc: ["'self'", "'unsafe-inline'"],
      connectSrc: ["'self'"], imgSrc: ["'self'", 'data:']
    }
  }
}));
app.use(express.json({ limit: '12kb' }));
app.use(express.static('public', { extensions: ['html'] }));

function adminOnly(req, res, next) {
  const token = (req.get('authorization') || '').replace(/^Bearer\s+/i, '');
  const expires = sessions.get(token);
  if (!token || !expires || expires <= Date.now()) {
    if (token) sessions.delete(token);
    return res.status(401).json({ ok: false, error: 'Admin session expired. Sign in again.' });
  }
  next();
}
function keyInput(req) {
  return {
    key: String(req.body?.key ?? '').trim().toUpperCase(),
    device: String(req.body?.device ?? '').trim().slice(0, 128)
  };
}
function isKeyShapeValid(key) {
  return /^SACRED-[A-F0-9]{8}-[A-F0-9]{8}-[A-F0-9]{8}$/.test(key);
}
function keyStatus(row) {
  const expiresAt = row.expires_at ? new Date(row.expires_at) : null;
  const remainingSeconds = expiresAt ? Math.max(0, Math.floor((expiresAt.getTime() - Date.now()) / 1000)) : null;
  return {
    valid: true,
    id: String(row.id),
    label: row.label,
    createdAt: row.created_at,
    expiresAt: expiresAt ? expiresAt.toISOString() : null,
    remainingSeconds,
    maxDevices: row.max_devices,
    deviceCount: row.devices?.length ?? 0
  };
}

app.post('/api/admin/login', (req, res) => {
  const username = String(req.body?.username || '');
  const password = String(req.body?.password || '');
  if (!ADMIN_USERNAME || !ADMIN_PASSWORD ||
      !safeEqual(username, ADMIN_USERNAME) || !safeEqual(password, ADMIN_PASSWORD)) {
    return res.status(401).json({ ok: false, error: 'Invalid admin credentials.' });
  }
  const session = crypto.randomBytes(32).toString('hex');
  sessions.set(session, Date.now() + SESSION_MS);
  res.json({ ok: true, session, expiresIn: SESSION_MS / 1000 });
});

app.get('/api/health', async (_req, res) => {
  try {
    await pool.query('SELECT 1');
    res.json({ ok: true, service: 'SACRED Key API' });
  } catch {
    res.status(503).json({ ok: false, error: 'Database unavailable' });
  }
});

app.post('/api/keys/generate', adminOnly, async (req, res) => {
  const days = Number(req.body?.days ?? 30);
  const maxDevices = Number(req.body?.maxDevices ?? 1);
  const label = String(req.body?.label ?? 'SACRED key').trim().slice(0, 80) || 'SACRED key';
  if (!Number.isInteger(days) || days < 1 || days > 3650 ||
      !Number.isInteger(maxDevices) || maxDevices < 1 || maxDevices > 20) {
    return res.status(400).json({ ok: false, error: 'days must be 1–3650; maxDevices must be 1–20' });
  }
  const key = makeKey();
  try {
    const result = await pool.query(
      `INSERT INTO license_keys (key_hash,label,expires_at,max_devices)
       VALUES ($1,$2,NOW()+($3 * INTERVAL '1 day'),$4)
       RETURNING id,created_at,expires_at,max_devices,label`,
      [hash(key), label, days, maxDevices]
    );
    res.status(201).json({ ok: true, key, record: result.rows[0] });
  } catch {
    res.status(500).json({ ok: false, error: 'Could not create key' });
  }
});

app.post('/api/keys/verify', async (req, res) => {
  const { key, device } = keyInput(req);
  if (!isKeyShapeValid(key) || !device) {
    return res.status(400).json({ ok: true, valid: false, reason: 'Invalid request' });
  }
  let client;
  try {
    client = await pool.connect();
    await client.query('BEGIN');
    const found = await client.query(
      'SELECT * FROM license_keys WHERE key_hash=$1 FOR UPDATE',
      [hash(key)]
    );
    if (!found.rowCount) {
      await client.query('ROLLBACK');
      return res.json({ ok: true, valid: false, reason: 'Key not found' });
    }
    const row = found.rows[0];
    if (row.revoked_at) {
      await client.query('ROLLBACK');
      return res.json({ ok: true, valid: false, reason: 'Key revoked' });
    }
    if (row.expires_at && new Date(row.expires_at) <= new Date()) {
      await client.query('ROLLBACK');
      return res.json({ ok: true, valid: false, reason: 'Key expired' });
    }
    const devices = row.devices || [];
    if (!devices.includes(device) && devices.length >= row.max_devices) {
      await client.query('ROLLBACK');
      return res.json({ ok: true, valid: false, reason: 'Device limit reached' });
    }
    const updated = await client.query(
      `UPDATE license_keys
       SET devices=CASE WHEN $2=ANY(devices) THEN devices ELSE array_append(devices,$2) END,
           last_used_at=NOW()
       WHERE id=$1
       RETURNING id,label,created_at,expires_at,max_devices,devices`,
      [row.id, device]
    );
    await client.query('COMMIT');
    return res.json({ ok: true, ...keyStatus(updated.rows[0]) });
  } catch {
    if (client) await client.query('ROLLBACK').catch(() => {});
    return res.status(500).json({ ok: false, valid: false, error: 'Verification failed' });
  } finally {
    client?.release();
  }
});

app.post('/api/keys/status', async (req, res) => {
  const { key, device } = keyInput(req);
  if (!isKeyShapeValid(key) || !device) {
    return res.status(400).json({ ok: true, valid: false, reason: 'Invalid request' });
  }
  try {
    const found = await pool.query(
      `SELECT id,label,created_at,expires_at,revoked_at,max_devices,devices
       FROM license_keys WHERE key_hash=$1`,
      [hash(key)]
    );
    if (!found.rowCount) return res.json({ ok: true, valid: false, reason: 'Key not found' });
    const row = found.rows[0];
    if (row.revoked_at) return res.json({ ok: true, valid: false, reason: 'Key revoked' });
    if (row.expires_at && new Date(row.expires_at) <= new Date()) {
      return res.json({ ok: true, valid: false, reason: 'Key expired' });
    }
    if (!(row.devices || []).includes(device)) {
      return res.json({ ok: true, valid: false, reason: 'Device not registered' });
    }
    return res.json({ ok: true, ...keyStatus(row) });
  } catch {
    return res.status(500).json({ ok: false, valid: false, error: 'Could not read key status' });
  }
});

app.get('/api/keys', adminOnly, async (_req, res) => {
  try {
    const result = await pool.query(
      `SELECT id,label,created_at,expires_at,revoked_at,max_devices,
              cardinality(devices) AS device_count,last_used_at
       FROM license_keys ORDER BY id DESC LIMIT 200`
    );
    res.json({ ok: true, keys: result.rows });
  } catch {
    res.status(500).json({ ok: false, error: 'Could not load keys' });
  }
});

app.post('/api/keys/:id/revoke', adminOnly, async (req, res) => {
  if (!/^\d+$/.test(req.params.id)) return res.status(400).json({ ok: false, error: 'Invalid ID' });
  try {
    const result = await pool.query(
      'UPDATE license_keys SET revoked_at=NOW() WHERE id=$1 AND revoked_at IS NULL RETURNING id',
      [req.params.id]
    );
    res.json({ ok: true, revoked: result.rowCount === 1 });
  } catch {
    res.status(500).json({ ok: false, error: 'Could not revoke key' });
  }
});

app.use((_req, res) => res.status(404).json({ ok: false, error: 'Not found' }));

async function start() {
  if (!DATABASE_URL || !ADMIN_USERNAME || !ADMIN_PASSWORD) {
    throw new Error('DATABASE_URL, ADMIN_USERNAME and ADMIN_PASSWORD are required');
  }
  await pool.query(`CREATE TABLE IF NOT EXISTS license_keys (
    id BIGSERIAL PRIMARY KEY,
    key_hash CHAR(64) UNIQUE NOT NULL,
    label TEXT NOT NULL DEFAULT 'SACRED key',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,
    max_devices INTEGER NOT NULL DEFAULT 1 CHECK (max_devices BETWEEN 1 AND 20),
    devices TEXT[] NOT NULL DEFAULT '{}',
    last_used_at TIMESTAMPTZ
  )`);
  await pool.query('CREATE INDEX IF NOT EXISTS license_keys_created_at_idx ON license_keys(created_at DESC)');
  await pool.query(`
    UPDATE license_keys AS license
    SET devices = COALESCE((
      SELECT array_agg(DISTINCT CASE
        WHEN device_id ~ '^[0-9]+:[0-9]+$' THEN split_part(device_id, ':', 1)
        ELSE device_id
      END)
      FROM unnest(license.devices) AS device_id
    ), '{}')
    WHERE EXISTS (
      SELECT 1 FROM unnest(license.devices) AS device_id
      WHERE device_id ~ '^[0-9]+:[0-9]+$'
    )
  `);
  app.listen(PORT, '0.0.0.0', () => console.log(`SACRED Key API listening on ${PORT}`));
}
start().catch(error => {
  console.error(error.message);
  process.exit(1);
});
