import express from 'express';
import helmet from 'helmet';
import pg from 'pg';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const { Pool } = pg;
const app = express();
const root = path.dirname(fileURLToPath(import.meta.url));
const appConfig = JSON.parse(fs.readFileSync(path.join(root,'config.json'),'utf8'));
const PORT = Number(appConfig.server?.port || 3000);
const HOST = String(appConfig.server?.host || '0.0.0.0');
const DATABASE_URL = String(appConfig.database?.url || '').trim();
const ADMIN_USERNAME = String(appConfig.admin?.username || '');
const ADMIN_PASSWORD = String(appConfig.admin?.password || '');
const SESSION_SECRET = String(appConfig.security?.sessionSecret || '');
const SESSION_HOURS = Number(appConfig.security?.sessionHours || 8);
const pool = new Pool({connectionString:DATABASE_URL,ssl:appConfig.database?.ssl?{rejectUnauthorized:false}:undefined,max:Number(appConfig.database?.poolMax || 8),idleTimeoutMillis:30000,connectionTimeoutMillis:10000});
const publicConfig = appConfig;
const sessions = new Map(), challenges = new Map(), taskSessions = new Map(), limits = new Map();
const SESSION_MS=SESSION_HOURS*60*60*1000, CHALLENGE_MS=3*60*1000, TASK_MS=30*60*1000;
const hash=v=>crypto.createHash('sha256').update(String(v)).digest('hex');
const makeKey=()=>`SACRED-${crypto.randomBytes(4).toString('hex').toUpperCase()}-${crypto.randomBytes(4).toString('hex').toUpperCase()}-${crypto.randomBytes(4).toString('hex').toUpperCase()}`;
const safeEqual=(a,b)=>{const x=Buffer.from(String(a)),y=Buffer.from(String(b));return x.length===y.length&&crypto.timingSafeEqual(x,y)};
const keyEncryptionSecret=()=>crypto.createHash('sha256').update(SESSION_SECRET).digest();
function encryptKey(value){
  const iv=crypto.randomBytes(12);
  const cipher=crypto.createCipheriv('aes-256-gcm',keyEncryptionSecret(),iv);
  const encrypted=Buffer.concat([cipher.update(String(value),'utf8'),cipher.final()]);
  return [iv.toString('base64'),cipher.getAuthTag().toString('base64'),encrypted.toString('base64')].join('.');
}
function decryptKey(value){
  const [ivPart,tagPart,dataPart]=String(value||'').split('.');
  if(!ivPart||!tagPart||!dataPart) return null;
  try{
    const decipher=crypto.createDecipheriv('aes-256-gcm',keyEncryptionSecret(),Buffer.from(ivPart,'base64'));
    decipher.setAuthTag(Buffer.from(tagPart,'base64'));
    return Buffer.concat([decipher.update(Buffer.from(dataPart,'base64')),decipher.final()]).toString('utf8');
  }catch{return null}
}

const ip=req=>String(req.headers['x-forwarded-for']||req.socket.remoteAddress||'unknown').split(',')[0].trim();
function rateLimit(name,max,windowMs){return(req,res,next)=>{const k=`${name}:${ip(req)}`,now=Date.now(),v=limits.get(k)||{count:0,reset:now+windowMs};if(v.reset<=now){v.count=0;v.reset=now+windowMs}v.count++;limits.set(k,v);if(v.count>max)return res.status(429).json({ok:false,error:'Too many requests. Please wait and try again.'});next()}}
function adminOnly(req,res,next){const token=(req.get('authorization')||'').replace(/^Bearer\s+/i,'');const expires=sessions.get(token);if(!token||!expires||expires<=Date.now()){if(token)sessions.delete(token);return res.status(401).json({ok:false,error:'Admin session expired. Sign in again.'})}next()}
function cleanDevice(v){return String(v??'').trim().slice(0,256)}
function cleanKey(v){return String(v??'').trim().toUpperCase()}
function keyShape(v){return /^SACRED-[A-F0-9]{8}-[A-F0-9]{8}-[A-F0-9]{8}$/.test(v)}
function keyInfo(row){const exp=row.expires_at?new Date(row.expires_at):null;return{valid:true,id:String(row.id),label:row.label,activatedAt:row.activated_at,expiresAt:exp?exp.toISOString():null,remainingSeconds:exp?Math.max(0,Math.floor((exp-Date.now())/1000)):null,deviceBound:Boolean(row.device_hash)}}
function taskSession(req){const id=String(req.body?.session||'');const s=taskSessions.get(id);if(!s||s.expires<Date.now())return null;return s}
app.disable('x-powered-by');
app.use(helmet({contentSecurityPolicy:{directives:{defaultSrc:["'self'"],scriptSrc:["'self'"],styleSrc:["'self'","'unsafe-inline'"],connectSrc:["'self'"],imgSrc:["'self'",'data:','blob:']}}}));
app.use(express.json({limit:'16kb'}));
app.use(express.static(path.join(root,'public'),{extensions:['html']}));
app.get('/api/health',async(_req,res)=>{try{await pool.query('SELECT 1');res.json({ok:true,service:'SACRED Key API',version:'1.9.0'})}catch{res.status(503).json({ok:false,error:'Database unavailable'})}});
app.get('/api/public/config',(_req,res)=>res.json({ok:true,config:{websiteTitle:publicConfig.websiteTitle,brand:publicConfig.brand,telegramUrl:publicConfig.telegramUrl,youtubeUrl:publicConfig.youtubeUrl,keyDurationHours:24,tasks:publicConfig.tasks,captcha:publicConfig.captcha}}));
app.post('/api/tasks/start',rateLimit('task-start',12,10*60*1000),(_req,res)=>{const id=crypto.randomBytes(24).toString('hex');taskSessions.set(id,{expires:Date.now()+TASK_MS,completed:new Set(),captchaPassed:false});res.json({ok:true,session:id,expiresIn:Math.floor(TASK_MS/1000)})});
app.get('/api/tasks/status',rateLimit('task-status',60,10*60*1000),(req,res)=>{const id=String(req.query.session||'');const s=taskSessions.get(id);if(!s||s.expires<Date.now()){if(s)taskSessions.delete(id);return res.status(400).json({ok:false,error:'Task session expired. Start a new session.'})}res.json({ok:true,completed:[...s.completed],allCompleted:s.completed.size===2,captchaPassed:s.captchaPassed})});
app.post('/api/tasks/open',rateLimit('task-open',30,10*60*1000),(req,res)=>{const s=taskSession(req);const task=String(req.body?.task||'');if(!s)return res.status(400).json({ok:false,error:'Task session expired. Restart the process.'});if(!['telegram','youtube'].includes(task))return res.status(400).json({ok:false,error:'Unknown task.'});if(s.completed.has(task))return res.json({ok:true,alreadyCompleted:true,waitSeconds:0});if(!s.openedAt)s.openedAt=new Map();s.openedAt.set(task,Date.now());res.json({ok:true,waitSeconds:10})});
app.post('/api/tasks/complete',rateLimit('task-complete',30,10*60*1000),(req,res)=>{const s=taskSession(req);const task=String(req.body?.task||'');if(!s)return res.status(400).json({ok:false,error:'Task session expired. Restart the process.'});if(!['telegram','youtube'].includes(task))return res.status(400).json({ok:false,error:'Unknown task.'});if(s.completed.has(task))return res.json({ok:true,completed:[...s.completed],allCompleted:s.completed.size===2});const opened=s.openedAt?.get(task)||0;const remaining=Math.ceil((10000-(Date.now()-opened))/1000);if(!opened||remaining>0)return res.status(429).json({ok:false,error:`Wait ${Math.max(1,remaining)} more seconds after opening the task.`,remainingSeconds:Math.max(1,remaining)});s.completed.add(task);s.openedAt.delete(task);res.json({ok:true,completed:[...s.completed],allCompleted:s.completed.size===2,note:'Completion is user-attested; the site cannot independently confirm membership or subscription without platform authentication.'})});
const symbols=['◆','●','▲','★','■','✦','⬟','✚','♥','☀','⬢','✿'];
app.get('/api/captcha/challenge',rateLimit('captcha-new',20,10*60*1000),(req,res)=>{const sid=String(req.query.session||'');const s=taskSessions.get(sid);if(!s||s.expires<Date.now()||s.completed.size!==2)return res.status(400).json({ok:false,error:'Complete both tasks first.'});const target=symbols[crypto.randomInt(symbols.length)];const wanted=new Set();const targetCount=2+crypto.randomInt(3);while(wanted.size<targetCount)wanted.add(crypto.randomInt(9));const distractors=symbols.filter(symbol=>symbol!==target);const tiles=Array.from({length:9},(_,index)=>wanted.has(index)?target:distractors[crypto.randomInt(distractors.length)]);const id=crypto.randomBytes(18).toString('hex');challenges.set(id,{session:sid,target,answer:[...wanted].sort((a,b)=>a-b),expires:Date.now()+CHALLENGE_MS,used:false});res.json({ok:true,id,target,tiles,expiresIn:CHALLENGE_MS/1000,instruction:`Select every tile containing ${target}`})});
app.post('/api/captcha/verify',rateLimit('captcha-verify',30,10*60*1000),(req,res)=>{const s=taskSession(req);const id=String(req.body?.challenge||'');const c=challenges.get(id);if(!s||!c||c.session!==String(req.body?.session||'')||c.used||c.expires<Date.now())return res.status(400).json({ok:false,verified:false,error:'Challenge expired. Refresh and try again.'});c.used=true;const got=Array.isArray(req.body?.selected)?req.body.selected.map(Number).filter(Number.isInteger).sort((a,b)=>a-b):[];const pass=got.length===c.answer.length&&got.every((n,i)=>n===c.answer[i]);if(pass)s.captchaPassed=true;res.json({ok:true,verified:pass,error:pass?null:'That selection was not correct. Try another challenge.'})});
app.post('/api/keys/generate',rateLimit('key-generate',8,60*60*1000),async(req,res)=>{
  const s=taskSession(req),device=cleanDevice(req.body?.device);
  if(!s||s.completed.size!==2||!s.captchaPassed)return res.status(403).json({ok:false,error:'Complete both community tasks and pass CAPTCHA before generating a key.'});
  if(device.length<16||device.length>256)return res.status(400).json({ok:false,error:'The device identifier must be between 16 and 256 characters.'});
  try{
    const deviceHash=hash(device);
    const banned=await pool.query('SELECT device_hash FROM banned_devices WHERE device_hash=$1 AND revoked_at IS NULL',[deviceHash]);
    if(banned.rowCount)return res.status(403).json({ok:false,error:'This device is blocked by an administrator.'});
    const existing=await pool.query(`SELECT id,key_ciphertext,created_at,activated_at,expires_at FROM license_keys WHERE device_hash=$1 AND revoked_at IS NULL AND (expires_at IS NULL OR expires_at>NOW()) ORDER BY created_at DESC LIMIT 1`,[deviceHash]);
    if(existing.rowCount&&existing.rows[0].key_ciphertext){
      const saved=decryptKey(existing.rows[0].key_ciphertext);
      if(saved){taskSessions.delete(String(req.body.session));return res.json({ok:true,key:saved,id:String(existing.rows[0].id),existing:true,activation:'Your existing key was restored. It remains the same until it expires.'})}
    }
    const key=makeKey(),ciphertext=encryptKey(key);
    const result=await pool.query(`INSERT INTO license_keys(key_hash,key_ciphertext,label,created_at,expires_at,device_hash,max_devices) VALUES($1,$2,'SACRED 24-HOUR KEY',NOW(),NULL,$3,1) RETURNING id,created_at`,[hash(key),ciphertext,deviceHash]);
    if(!result.rowCount)throw new Error('Database did not confirm the inserted key.');
    taskSessions.delete(String(req.body.session));
    res.status(201).json({ok:true,key,id:String(result.rows[0].id),activation:'Key saved. The 24-hour period starts on its first successful Lua verification.',deviceBound:true});
  }catch(e){
    console.error('[key-generate] database operation failed:',e?.code||'NO_CODE',e?.message||e);
    let error='Key generation failed. Check the database connection and schema, then retry.';
    if(e?.code==='42P01')error='The license database table is missing. Restart the service to run database setup.';
    else if(e?.code==='42703')error='The license database schema is outdated. Restart the service to apply migrations.';
    else if(e?.code==='ECONNREFUSED'||e?.code==='ETIMEDOUT')error='The database is unreachable. Check database.url and database availability.';
    res.status(500).json({ok:false,error});
  }
});
app.post('/api/keys/recover',rateLimit('key-recover',30,10*60*1000),async(req,res)=>{
  const device=cleanDevice(req.body?.device);
  if(device.length<16||device.length>256)return res.status(400).json({ok:false,error:'Invalid device identifier.'});
  try{
    const deviceHash=hash(device);
    const banned=await pool.query('SELECT 1 FROM banned_devices WHERE device_hash=$1 AND revoked_at IS NULL',[deviceHash]);
    if(banned.rowCount)return res.status(403).json({ok:false,error:'This device is blocked by an administrator.'});
    const result=await pool.query(`SELECT id,key_ciphertext,created_at,activated_at,expires_at,revoked_at FROM license_keys WHERE device_hash=$1 AND revoked_at IS NULL AND (expires_at IS NULL OR expires_at>NOW()) ORDER BY created_at DESC LIMIT 1`,[deviceHash]);
    if(!result.rowCount||!result.rows[0].key_ciphertext)return res.status(404).json({ok:false,error:'No recoverable active key was found for this device.'});
    const row=result.rows[0],key=decryptKey(row.key_ciphertext);
    if(!key)return res.status(500).json({ok:false,error:'Saved key could not be decrypted. Check the server session secret.'});
    res.json({ok:true,key,id:String(row.id),expiresAt:row.expires_at?new Date(row.expires_at).toISOString():null,activatedAt:row.activated_at,existing:true});
  }catch(e){console.error('[key-recover]',e?.code||'ERROR',e?.message||e);res.status(500).json({ok:false,error:'Could not recover the saved key.'})}
});
app.post('/api/keys/verify',rateLimit('key-verify',30,10*60*1000),async(req,res)=>{const key=cleanKey(req.body?.key),device=cleanDevice(req.body?.device);if(!keyShape(key)||!device)return res.status(400).json({ok:true,valid:false,reason:'Invalid key or device identifier.'});let client;try{client=await pool.connect();await client.query('BEGIN');if((await client.query('SELECT 1 FROM banned_devices WHERE device_hash=$1 AND revoked_at IS NULL',[hash(device)])).rowCount){await client.query('ROLLBACK');return res.json({ok:true,valid:false,reason:'Device blocked.'})}const found=await client.query('SELECT * FROM license_keys WHERE key_hash=$1 FOR UPDATE',[hash(key)]);if(!found.rowCount){await client.query('ROLLBACK');return res.json({ok:true,valid:false,reason:'Key not found.'})}const row=found.rows[0];if(row.revoked_at){await client.query('ROLLBACK');return res.json({ok:true,valid:false,reason:'Key revoked.'})}if(row.expires_at&&new Date(row.expires_at)<=new Date()){await client.query('ROLLBACK');return res.json({ok:true,valid:false,reason:'Key expired.'})}if(row.device_hash&&row.device_hash!==hash(device)){await client.query('ROLLBACK');return res.json({ok:true,valid:false,reason:'Device mismatch.'})}const updated=await client.query(`UPDATE license_keys SET device_hash=COALESCE(device_hash,$2),activated_at=COALESCE(activated_at,NOW()),expires_at=COALESCE(expires_at,NOW()+INTERVAL '24 hours'),last_used_at=NOW() WHERE id=$1 RETURNING id,label,activated_at,expires_at,device_hash`,[row.id,hash(device)]);await client.query('COMMIT');return res.json({ok:true,...keyInfo(updated.rows[0])})}catch(e){if(client)await client.query('ROLLBACK').catch(()=>{});console.error(e);res.status(500).json({ok:false,valid:false,error:'Verification failed.'})}finally{client?.release()}});
app.post('/api/keys/status',rateLimit('key-status',60,10*60*1000),async(req,res)=>{const key=cleanKey(req.body?.key),device=cleanDevice(req.body?.device);if(!keyShape(key)||!device)return res.status(400).json({ok:true,valid:false,reason:'Invalid request.'});try{const r=await pool.query('SELECT id,label,activated_at,expires_at,revoked_at,device_hash FROM license_keys WHERE key_hash=$1',[hash(key)]);if(!r.rowCount)return res.json({ok:true,valid:false,reason:'Key not found.'});const x=r.rows[0];if(x.revoked_at)return res.json({ok:true,valid:false,reason:'Key revoked.'});if(x.expires_at&&new Date(x.expires_at)<=new Date())return res.json({ok:true,valid:false,reason:'Key expired.'});if(x.device_hash!==hash(device))return res.json({ok:true,valid:false,reason:'Device mismatch.'});res.json({ok:true,...keyInfo(x)})}catch{res.status(500).json({ok:false,valid:false,error:'Status lookup failed.'})}});
app.post('/api/admin/login',rateLimit('admin-login',8,15*60*1000),(req,res)=>{const u=String(req.body?.username||''),p=String(req.body?.password||'');if(!ADMIN_USERNAME||!ADMIN_PASSWORD||!safeEqual(u,ADMIN_USERNAME)||!safeEqual(p,ADMIN_PASSWORD))return res.status(401).json({ok:false,error:'Invalid admin credentials.'});const nonce=crypto.randomBytes(32).toString('hex');const signature=crypto.createHmac('sha256',SESSION_SECRET).update(nonce).digest('hex');const token=`${nonce}.${signature}`;sessions.set(token,Date.now()+SESSION_MS);res.json({ok:true,session:token,expiresIn:SESSION_MS/1000})});
app.get('/api/admin/overview',adminOnly,async(_req,res)=>{try{const r=await pool.query(`SELECT COUNT(*)::int total,COUNT(*) FILTER(WHERE revoked_at IS NULL AND (expires_at IS NULL OR expires_at>NOW()))::int active,COUNT(*) FILTER(WHERE expires_at<=NOW())::int expired,COUNT(DISTINCT device_hash) FILTER(WHERE device_hash IS NOT NULL)::int devices FROM license_keys`);res.json({ok:true,...r.rows[0]})}catch{res.status(500).json({ok:false,error:'Could not load dashboard.'})}});
app.get('/api/admin/keys',adminOnly,async(req,res)=>{const q=String(req.query.q||'').trim().slice(0,80);try{const r=await pool.query(`SELECT id,label,created_at,activated_at,expires_at,revoked_at,device_hash,last_used_at FROM license_keys WHERE ($1='' OR id::text ILIKE '%'||$1||'%' OR label ILIKE '%'||$1||'%') ORDER BY id DESC LIMIT 250`,[q]);res.json({ok:true,keys:r.rows.map(x=>({...x,device:x.device_hash?x.device_hash.slice(0,12)+'…':null}))})}catch{res.status(500).json({ok:false,error:'Could not load keys.'})}});
app.post('/api/admin/keys/:id/revoke',adminOnly,async(req,res)=>{if(!/^\d+$/.test(req.params.id))return res.status(400).json({ok:false,error:'Invalid ID.'});try{const r=await pool.query('UPDATE license_keys SET revoked_at=NOW() WHERE id=$1 AND revoked_at IS NULL RETURNING id',[req.params.id]);res.json({ok:true,revoked:r.rowCount===1})}catch{res.status(500).json({ok:false,error:'Could not revoke key.'})}});
app.delete('/api/admin/keys/:id',adminOnly,async(req,res)=>{
  if(!/^\d+$/.test(req.params.id))return res.status(400).json({ok:false,error:'Invalid ID.'});
  let client;
  try{
    client=await pool.connect();
    await client.query('BEGIN');
    const result=await client.query('DELETE FROM license_keys WHERE id=$1 RETURNING id,device_hash',[req.params.id]);
    if(!result.rowCount){await client.query('ROLLBACK');return res.status(404).json({ok:false,error:'Key not found.'})}
    const deviceHash=result.rows[0].device_hash;
    const unbanned=deviceHash?await client.query('DELETE FROM banned_devices WHERE device_hash=$1',[deviceHash]):{rowCount:0};
    await client.query('COMMIT');
    res.json({ok:true,deleted:1,unbanned:unbanned.rowCount,id:String(result.rows[0].id)});
  }catch(e){
    if(client)await client.query('ROLLBACK').catch(()=>{});
    console.error('[admin-key-delete]',e?.code||'ERROR',e?.message||e);
    res.status(500).json({ok:false,error:'Could not permanently delete key.'});
  }finally{client?.release()}
});
app.delete('/api/admin/keys',adminOnly,async(_req,res)=>{
  let client;
  try{
    client=await pool.connect();
    await client.query('BEGIN');
    const keys=await client.query('SELECT COUNT(*)::int AS count FROM license_keys');
    const bans=await client.query('SELECT COUNT(*)::int AS count FROM banned_devices');
    await client.query('TRUNCATE TABLE license_keys, banned_devices RESTART IDENTITY');
    await client.query('COMMIT');
    res.json({ok:true,deletedAll:true,deletedKeys:keys.rows[0].count,deletedBannedDevices:bans.rows[0].count});
  }catch(e){
    if(client)await client.query('ROLLBACK').catch(()=>{});
    console.error('[admin-keys-delete-all]',e?.code||'ERROR',e?.message||e);
    res.status(500).json({ok:false,error:'Could not delete all keys and device bans.'});
  }finally{client?.release()}
});
app.post('/api/admin/devices/ban',adminOnly,async(req,res)=>{const device=String(req.body?.deviceHash||'').trim();if(!/^[a-f0-9]{64}$/.test(device))return res.status(400).json({ok:false,error:'Provide a full SHA-256 device hash.'});try{await pool.query('INSERT INTO banned_devices(device_hash,reason) VALUES($1,$2) ON CONFLICT(device_hash) DO UPDATE SET revoked_at=NULL,reason=EXCLUDED.reason',[device,String(req.body?.reason||'Admin action').slice(0,120)]);res.json({ok:true})}catch{res.status(500).json({ok:false,error:'Could not ban device.'})}});
app.get('/api/admin/config',adminOnly,(_req,res)=>res.json({ok:true,config:publicConfig}));
app.put('/api/admin/config',adminOnly,(req,res)=>{const c=req.body?.config||{};for(const k of ['telegramUrl','youtubeUrl']){try{const u=new URL(String(c[k]||''));if(u.protocol!=='https:')throw Error();publicConfig[k]=u.toString()}catch{return res.status(400).json({ok:false,error:`Invalid ${k}.`})}}publicConfig.websiteTitle=String(c.websiteTitle||publicConfig.websiteTitle).slice(0,80);publicConfig.brand=String(c.brand||'SACRED').slice(0,32);publicConfig.tasks[0].label=String(c.telegramLabel||'Join our Telegram channel').slice(0,80);publicConfig.tasks[1].label=String(c.youtubeLabel||'Visit our YouTube channel').slice(0,80);try{fs.writeFileSync(path.join(root,'config.json'),JSON.stringify(publicConfig,null,2));res.json({ok:true,config:publicConfig})}catch{res.status(500).json({ok:false,error:'Could not save config.'})}});
app.use((_req,res)=>res.status(404).json({ok:false,error:'Not found.'}));
async function start(){if(!DATABASE_URL||DATABASE_URL==='PASTE_YOUR_POSTGRESQL_CONNECTION_URL_HERE')throw new Error('Set database.url in config.json to your PostgreSQL connection URL.');if(!ADMIN_USERNAME||!ADMIN_PASSWORD||!SESSION_SECRET)throw new Error('Set admin.username, admin.password, and security.sessionSecret in config.json.');await pool.query(`CREATE TABLE IF NOT EXISTS license_keys(id BIGSERIAL PRIMARY KEY,key_hash CHAR(64) UNIQUE NOT NULL,label TEXT NOT NULL DEFAULT 'SACRED key',created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),activated_at TIMESTAMPTZ,expires_at TIMESTAMPTZ,revoked_at TIMESTAMPTZ,device_hash CHAR(64),max_devices INTEGER NOT NULL DEFAULT 1,last_used_at TIMESTAMPTZ)`);await pool.query(`ALTER TABLE license_keys ADD COLUMN IF NOT EXISTS activated_at TIMESTAMPTZ`);await pool.query(`ALTER TABLE license_keys ADD COLUMN IF NOT EXISTS device_hash CHAR(64)`);await pool.query(`ALTER TABLE license_keys ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ`);await pool.query(`ALTER TABLE license_keys ADD COLUMN IF NOT EXISTS revoked_at TIMESTAMPTZ`);await pool.query(`ALTER TABLE license_keys ADD COLUMN IF NOT EXISTS max_devices INTEGER NOT NULL DEFAULT 1`);await pool.query(`ALTER TABLE license_keys ADD COLUMN IF NOT EXISTS last_used_at TIMESTAMPTZ`);await pool.query(`ALTER TABLE license_keys ADD COLUMN IF NOT EXISTS key_ciphertext TEXT`);await pool.query(`CREATE TABLE IF NOT EXISTS banned_devices(device_hash CHAR(64) PRIMARY KEY,reason TEXT NOT NULL DEFAULT 'Admin action',created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),revoked_at TIMESTAMPTZ)`);await pool.query('CREATE INDEX IF NOT EXISTS license_keys_created_at_idx ON license_keys(created_at DESC)');app.listen(PORT,HOST,()=>console.log(`SACRED Key API v1.9.0 listening on ${HOST}:${PORT}`))}
start().catch(e=>{console.error(e.message);process.exit(1)});
