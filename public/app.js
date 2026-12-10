const $ = id => document.getElementById(id);
let session = '';
async function api(path, options = {}) {
  const response = await fetch(path, { ...options, headers: { 'Content-Type': 'application/json', ...(session ? { Authorization: `Bearer ${session}` } : {}), ...(options.headers || {}) } });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || data.ok === false) throw new Error(data.error || data.reason || `HTTP ${response.status}`);
  return data;
}
$('login').addEventListener('click', async () => {
  $('login').disabled = true; $('loginMessage').textContent = 'Authenticating…';
  try { const data = await api('/api/admin/login', { method: 'POST', body: JSON.stringify({ username: $('username').value, password: $('password').value }) }); session = data.session; $('loginPanel').classList.add('hidden'); $('adminArea').classList.remove('hidden'); $('loginMessage').textContent = ''; await refresh(); }
  catch (e) { $('loginMessage').textContent = e.message; } finally { $('login').disabled = false; }
});
$('logout').addEventListener('click', () => { session = ''; $('adminArea').classList.add('hidden'); $('loginPanel').classList.remove('hidden'); $('password').value = ''; });
$('generate').addEventListener('click', async () => {
  $('generate').disabled = true; $('message').textContent = '';
  try { const data = await api('/api/keys/generate', { method: 'POST', body: JSON.stringify({ days: Number($('days').value), maxDevices: Number($('devices').value), label: $('label').value }) }); $('key').textContent = data.key; $('output').classList.remove('hidden'); $('message').textContent = 'Key created. Save it now; plaintext is shown only once.'; $('message').style.color = '#86efac'; await refresh(); }
  catch (e) { $('message').textContent = e.message; $('message').style.color = '#fca5a5'; } finally { $('generate').disabled = false; }
});
$('copy').addEventListener('click', async () => { try { await navigator.clipboard.writeText($('key').textContent); $('copy').textContent = 'COPIED'; } catch { $('message').textContent = 'Clipboard unavailable; copy manually.'; } });
async function refresh() {
  $('rows').innerHTML = '<tr><td colspan="5" class="muted">Loading…</td></tr>';
  try { const data = await api('/api/keys'); $('rows').innerHTML = data.keys.length ? data.keys.map(k => { const expired = k.expires_at && new Date(k.expires_at) <= new Date(); const status = k.revoked_at ? 'REVOKED' : expired ? 'EXPIRED' : 'ACTIVE'; return `<tr><td>#${k.id}<br><span class="muted">${escapeHtml(k.label)}</span></td><td>${k.expires_at ? new Date(k.expires_at).toLocaleString() : 'Never'}</td><td>${k.device_count}/${k.max_devices}</td><td class="${status === 'ACTIVE' ? 'good' : 'bad'}">${status}</td><td>${status === 'ACTIVE' ? `<button class="revoke" data-id="${k.id}">REVOKE</button>` : '—'}</td></tr>`; }).join('') : '<tr><td colspan="5" class="muted">No keys generated yet.</td></tr>'; }
  catch (e) { $('rows').innerHTML = `<tr><td colspan="5" class="bad">${escapeHtml(e.message)}</td></tr>`; }
}
function escapeHtml(v) { return String(v).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
$('refresh').addEventListener('click', refresh);
$('rows').addEventListener('click', async e => { const b = e.target.closest('[data-id]'); if (!b || !confirm(`Revoke key #${b.dataset.id}?`)) return; try { await api(`/api/keys/${b.dataset.id}/revoke`, { method: 'POST', body: '{}' }); await refresh(); } catch (err) { $('message').textContent = err.message; } });
