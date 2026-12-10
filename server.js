import 'dotenv/config';
import express from 'express';
import helmet from 'helmet';
import pg from 'pg';
import crypto from 'node:crypto';

const { Pool } = pg;
const app = express();
const pool = new Pool({ connectionString: process.env.DATABASE_URL, ssl: process.env.DATABASE_URL?.includes('sslmode=require') ? { rejectUnauthorized: false } : undefined, max: 5, idleTimeoutMillis: 30000, connectionTimeoutMillis: 10000 });
const PORT = Number(process.env.PORT || 3000);
const ADMIN_TOKEN = process.env.ADMIN_TOKEN || '';
const hash = value => crypto.createHash('sha256').update(value).digest('hex');
const makeKey = () => `SACRED-${crypto.randomBytes(4).toString('hex').toUpperCase()}-${crypto.randomBytes(4).toString('hex').toUpperCase()}-${crypto.randomBytes(4).toString('hex').toUpperCase()}`;

app.disable('x-powered-by');
app.use(helmet({ contentSecurityPolicy: { directives: { defaultSrc: ["'self'"], scriptSrc: ["'self'"], styleSrc: ["'self'", "'unsafe-inline'"], connectSrc: ["'self'"], imgSrc: ["'self'", 'data:'] } } }));
app.use(express.json({ limit: '12kb' }));
app.use(express.static('public', { extensions: ['html'] }));

app.post('/api/admin/login', (req, res) => {
  const password = String(req.body?.password ?? '');
  const supplied = Buffer.from(password);
  const expected = Buffer.from(ADMIN_TOKEN);
  const matches = expected.length > 0 && supplied.length === expected.length && crypto.timingSafeEqual(supplied, expected);
  if (!matches) return res.status(401).json({ ok: false, error: 'Invalid admin password' });
  res.json({ ok: true, token: ADMIN_TOKEN });
});

function adminOnly(req, res, next) {
  if (!ADMIN_TOKEN || req.get('authorization') !== `Bearer ${ADMIN_TOKEN}`) return res.status(401).json({ ok: false, error: 'Unauthorized' });
  next();
}

app.get('/api/health', async (_req, res) => {
  try { await pool.query('SELECT 1'); res.json({ ok: true, service: 'SACRED Key API' }); }
  catch { res.status(503).json({ ok: false, error: 'Database unavailable' }); }
});

app.post('/api/keys/generate', adminOnly, async (req, res) => {
  const days = Number(req.body?.days ?? 30);
  const maxDevices = Number(req.body?.maxDevices ?? 1);
  const label = String(req.body?.label ?? 'SACRED key').trim().slice(0, 80) || 'SACRED key';
  if (!Number.isInteger(days) || days < 1 || days > 3650 || !Number.isInteger(maxDevices) || maxDevices < 1 || maxDevices > 20) return res.status(400).json({ ok: false, error: 'days must be 1–3650; maxDevices must be 1–20' });
  const key = makeKey();
  try {
    const result = await pool.query('INSERT INTO license_keys (key_hash,label,expires_at,max_devices) VALUES ($1,$2,NOW()+($3 * INTERVAL \'1 day\'),$4) RETURNING id,created_at,expires_at,max_devices,label', [hash(key), label, days, maxDevices]);
    res.status(201).json({ ok: true, key, record: result.rows[0] });
  } catch { res.status(500).json({ ok: false, error: 'Could not create key' }); }
});

app.post('/api/keys/verify', async (req, res) => {
  const key = String(req.body?.key ?? '').trim().toUpperCase();
  const device = String(req.body?.device ?? '').trim().slice(0, 128);
  if (!/^SACRED-[A-F0-9]{8}-[A-F0-9]{8}-[A-F0-9]{8}$/.test(key) || !device) return res.status(400).json({ ok: false, valid: false, error: 'Invalid request' });
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const found = await client.query('SELECT * FROM license_keys WHERE key_hash=$1 FOR UPDATE', [hash(key)]);
    if (!found.rowCount) { await client.query('ROLLBACK'); return res.status(200).json({ ok: true, valid: false, reason: 'Key not found' }); }
    const row = found.rows[0];
    if (row.revoked_at) { await client.query('ROLLBACK'); return res.json({ ok: true, valid: false, reason: 'Key revoked' }); }
    if (row.expires_at && new Date(row.expires_at) <= new Date()) { await client.query('ROLLBACK'); return res.json({ ok: true, valid: false, reason: 'Key expired' }); }
    const devices = row.devices || [];
    if (!devices.includes(device) && devices.length >= row.max_devices) { await client.query('ROLLBACK'); return res.json({ ok: true, valid: false, reason: 'Device limit reached' }); }
    await client.query("UPDATE license_keys SET devices=CASE WHEN $2=ANY(devices) THEN devices ELSE array_append(devices,$2) END,last_used_at=NOW() WHERE id=$1", [row.id, device]);
    await client.query('COMMIT');
    res.json({ ok: true, valid: true, expiresAt: row.expires_at });
  } catch { await client.query('ROLLBACK'); res.status(500).json({ ok: false, valid: false, error: 'Verification failed' }); }
  finally { client.release(); }
});

app.get('/api/keys', adminOnly, async (_req, res) => {
  try {
    const result = await pool.query('SELECT id,label,created_at,expires_at,revoked_at,max_devices,cardinality(devices) AS device_count,last_used_at FROM license_keys ORDER BY id DESC LIMIT 200');
    res.json({ ok: true, keys: result.rows });
  } catch { res.status(500).json({ ok: false, error: 'Could not load keys' }); }
});

app.post('/api/keys/:id/revoke', adminOnly, async (req, res) => {
  if (!/^\d+$/.test(req.params.id)) return res.status(400).json({ ok: false, error: 'Invalid ID' });
  try {
    const result = await pool.query('UPDATE license_keys SET revoked_at=NOW() WHERE id=$1 AND revoked_at IS NULL RETURNING id', [req.params.id]);
    res.json({ ok: true, revoked: result.rowCount === 1 });
  } catch { res.status(500).json({ ok: false, error: 'Could not revoke key' }); }
});

app.use((_req, res) => res.status(404).json({ ok: false, error: 'Not found' }));

async function start() {
  if (!process.env.DATABASE_URL || !ADMIN_TOKEN) throw new Error('DATABASE_URL and ADMIN_TOKEN are required');
  await pool.query(`CREATE TABLE IF NOT EXISTS license_keys (id BIGSERIAL PRIMARY KEY,key_hash CHAR(64) UNIQUE NOT NULL,label TEXT NOT NULL DEFAULT 'SACRED key',created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),expires_at TIMESTAMPTZ,revoked_at TIMESTAMPTZ,max_devices INTEGER NOT NULL DEFAULT 1 CHECK (max_devices BETWEEN 1 AND 20),devices TEXT[] NOT NULL DEFAULT '{}',last_used_at TIMESTAMPTZ)`);
  app.listen(PORT, '0.0.0.0', () => console.log(`SACRED Key API listening on ${PORT}`));
}
start().catch(error => { console.error(error.message); process.exit(1); });
