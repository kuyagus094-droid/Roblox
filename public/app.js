const $ = id => document.getElementById(id);
const token = () => $('token').value.trim();
async function api(path, options = {}) {
  const response = await fetch(path, { ...options, headers: { 'Content-Type': 'application/json', ...(token() ? { Authorization: `Bearer ${token()}` } : {}), ...(options.headers || {}) } });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || data.ok === false) throw new Error(data.error || data.reason || `HTTP ${response.status}`);
  return data;
}
$('generate').addEventListener('click', async () => {
  $('generate').disabled = true; $('message').textContent = '';
  try {
    const data = await api('/api/keys/generate', { method: 'POST', body: JSON.stringify({ days: Number($('days').value), maxDevices: Number($('devices').value), label: $('label').value }) });
    $('key').textContent = data.key; $('output').classList.remove('hidden'); $('message').textContent = 'Key created. Save it now; the plaintext will not be shown again.'; $('message').style.color = '#86efac'; await refresh();
  } catch (error) { $('message').textContent = error.message; $('message').style.color = '#fca5a5'; }
  finally { $('generate').disabled = false; }
});
$('copy').addEventListener('click', async () => { try { await navigator.clipboard.writeText($('key').textContent); $('copy').textContent = 'COPIED'; } catch { $('message').textContent = 'Clipboard unavailable; select and copy the key manually.'; } });
async function refresh() {
  $('rows').innerHTML = '<tr><td colspan="5" class="muted">Loading…</td></tr>';
  try {
    const data = await api('/api/keys');
    $('rows').innerHTML = data.keys.length ? data.keys.map(k => {
      const expired = k.expires_at && new Date(k.expires_at) <= new Date();
      const status = k.revoked_at ? 'REVOKED' : expired ? 'EXPIRED' : 'ACTIVE';
      return `<tr><td>#${k.id}<br><span class="muted">${escapeHtml(k.label)}</span></td><td>${new Date(k.expires_at).toLocaleString()}</td><td>${k.device_count}/${k.max_devices}</td><td class="${status === 'ACTIVE' ? 'good' : 'bad'}">${status}</td><td>${status === 'ACTIVE' ? `<button class="revoke" data-id="${k.id}">REVOKE</button>` : '—'}</td></tr>`;
    }).join('') : '<tr><td colspan="5" class="muted">No keys generated yet.</td></tr>';
  } catch (error) { $('rows').innerHTML = `<tr><td colspan="5" class="bad">${escapeHtml(error.message)}</td></tr>`; }
}
function escapeHtml(value) { return String(value).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }
$('refresh').addEventListener('click', refresh);
$('rows').addEventListener('click', async event => { const button = event.target.closest('[data-id]'); if (!button || !confirm(`Revoke key #${button.dataset.id}?`)) return; try { await api(`/api/keys/${button.dataset.id}/revoke`, { method: 'POST', body: '{}' }); await refresh(); } catch (error) { $('message').textContent = error.message; } });
