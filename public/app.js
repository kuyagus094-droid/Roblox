const $ = id => document.getElementById(id);
let taskSession = sessionStorage.getItem('sacred.taskSession') || '';
let challengeId = '';
let selected = new Set();
let adminToken = '';
let siteConfig = {};
const completedTasks = new Set(JSON.parse(sessionStorage.getItem('sacred.completedTasks') || '[]'));
const pendingTasks = new Set();

async function api(path, options = {}) {
  const response = await fetch(path, {
    ...options,
    headers: {
      'Content-Type': 'application/json',
      ...(adminToken ? { Authorization: `Bearer ${adminToken}` } : {}),
      ...(options.headers || {})
    }
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || data.ok === false) {
    throw new Error(data.error || data.reason || `Request failed (HTTP ${response.status}).`);
  }
  return data;
}
const post = (path, data) => api(path, { method: 'POST', body: JSON.stringify(data) });
function msg(id, text, good = false) {
  const el = $(id);
  if (!el) return;
  el.textContent = text;
  el.style.color = good ? '#86efac' : '#fda4af';
}
function persistTasks() {
  sessionStorage.setItem('sacred.completedTasks', JSON.stringify([...completedTasks]));
  sessionStorage.setItem('sacred.taskSession', taskSession);
}
function renderTasks() {
  for (const task of ['telegram', 'youtube']) {
    const link = $(`${task === 'telegram' ? 'tg' : 'yt'}Link`);
    if (!link) continue;
    const done = completedTasks.has(task);
    link.textContent = done ? 'COMPLETED ✓' : 'OPEN';
    link.classList.toggle('completed', done);
    link.setAttribute('aria-disabled', String(done || pendingTasks.has(task)));
    if (done) link.removeAttribute('href');
    else link.href = task === 'telegram' ? siteConfig.telegramUrl : siteConfig.youtubeUrl;
  }
  $('taskCount').textContent = `${completedTasks.size} / 2`;
}
function updateSteps(n) {
  document.querySelectorAll('.step').forEach(el => el.classList.toggle('active', Number(el.dataset.step) <= n));
}
async function ensureTaskSession() {
  if (taskSession) {
    try {
      const status = await api(`/api/tasks/status?session=${encodeURIComponent(taskSession)}`);
      completedTasks.clear();
      status.completed.forEach(task => completedTasks.add(task));
      persistTasks();
      return;
    } catch {
      taskSession = '';
      completedTasks.clear();
      sessionStorage.removeItem('sacred.completedTasks');
    }
  }
  const started = await post('/api/tasks/start', {});
  taskSession = started.session;
  persistTasks();
}
async function init() {
  try {
    const config = await api('/api/public/config');
    siteConfig = config.config;
    document.title = siteConfig.websiteTitle;
    $('pageTitle').textContent = siteConfig.websiteTitle;
    $('tgLabel').textContent = siteConfig.tasks[0].label;
    $('ytLabel').textContent = siteConfig.tasks[1].label;
    $('tgLink').href = siteConfig.telegramUrl;
    $('ytLink').href = siteConfig.youtubeUrl;

    const params = new URLSearchParams(location.hash.startsWith('#') ? location.hash.slice(1) : '');
    const device = params.get('device') || '';
    $('deviceId').value = device;
    if (device.length >= 16 && device.length <= 256) {
      try {
        const saved = await post('/api/keys/recover', { device });
        if (saved.key) {
          showSavedKey(saved.key, saved.expiresAt);
          return;
        }
      } catch (error) {
        if (!/No recoverable active key/.test(error.message)) msg('taskMessage', error.message);
      }
    }

    await ensureTaskSession();
    renderTasks();
    if (completedTasks.size === 2) {
      $('captchaPanel').classList.remove('hidden');
      updateSteps(2);
      await loadCaptcha();
    }
  } catch (error) {
    msg('taskMessage', error.message);
  }
}
function showSavedKey(key, expiresAt) {
  $('taskPanel').classList.add('hidden');
  $('captchaPanel').classList.add('hidden');
  $('generatePanel').classList.remove('hidden');
  $('deviceId').value = new URLSearchParams(location.hash.startsWith('#') ? location.hash.slice(1) : '').get('device') || '';
  $('generateKey').classList.add('hidden');
  $('keyValue').textContent = key;
  $('keyResult').classList.remove('hidden');
  $('generateMessage').textContent = expiresAt ? `Your existing key is saved until ${new Date(expiresAt).toLocaleString()}.` : 'Your existing key is saved. Its 24-hour timer starts on first activation.';
  $('generateMessage').style.color = '#86efac';
  updateSteps(3);
}

// Open the community page first, then enforce a server-timed 10-second wait.
document.querySelectorAll('[data-task-link]').forEach(link => {
  link.addEventListener('click', async event => {
    event.preventDefault();
    const task = link.dataset.taskLink;
    if (completedTasks.has(task) || pendingTasks.has(task)) return;
    if (!taskSession) {
      msg('taskMessage', 'The task session is not ready. Refresh the page and try again.');
      return;
    }
    const destination = task === 'telegram' ? siteConfig.telegramUrl : siteConfig.youtubeUrl;
    window.open(destination, '_blank', 'noopener,noreferrer');
    pendingTasks.add(task);
    link.textContent = 'WAIT 10s';
    link.setAttribute('aria-disabled', 'true');
    try {
      await post('/api/tasks/open', { session: taskSession, task });
      for (let remaining = 10; remaining > 0; remaining--) {
        link.textContent = `WAIT ${remaining}s`;
        await new Promise(resolve => setTimeout(resolve, 1000));
      }
      const result = await post('/api/tasks/complete', { session: taskSession, task });
      completedTasks.clear();
      result.completed.forEach(value => completedTasks.add(value));
      persistTasks();
      renderTasks();
      if (result.allCompleted) {
        $('captchaPanel').classList.remove('hidden');
        updateSteps(2);
        await loadCaptcha();
      }
    } catch (error) {
      msg('taskMessage', error.message);
      link.textContent = 'OPEN';
      link.removeAttribute('aria-disabled');
    } finally {
      pendingTasks.delete(task);
    }
  });
});

async function loadCaptcha() {
  selected.clear();
  $('captchaGrid').innerHTML = '';
  $('captchaMessage').textContent = '';
  const data = await api(`/api/captcha/challenge?session=${encodeURIComponent(taskSession)}`);
  challengeId = data.id;
  $('target').textContent = data.target;
  $('captchaInstruction').textContent = data.instruction;
  data.tiles.forEach((symbol, index) => {
    const tile = document.createElement('button');
    tile.className = 'tile';
    tile.type = 'button';
    tile.textContent = symbol;
    tile.setAttribute('aria-label', `Tile ${index + 1}`);
    tile.addEventListener('click', () => {
      if (selected.has(index)) {
        selected.delete(index);
        tile.classList.remove('selected');
      } else {
        selected.add(index);
        tile.classList.add('selected');
      }
    });
    $('captchaGrid').append(tile);
  });
}
$('refreshCaptcha').addEventListener('click', () => loadCaptcha().catch(error => msg('captchaMessage', error.message)));
$('verifyCaptcha').addEventListener('click', async () => {
  $('verifyCaptcha').disabled = true;
  try {
    const data = await post('/api/captcha/verify', { session: taskSession, challenge: challengeId, selected: [...selected] });
    if (!data.verified) {
      msg('captchaMessage', data.error || 'Verification failed. Try again.');
      await loadCaptcha();
      return;
    }
    $('captchaPanel').classList.add('hidden');
    $('generatePanel').classList.remove('hidden');
    updateSteps(3);
  } catch (error) {
    msg('captchaMessage', error.message);
  } finally {
    $('verifyCaptcha').disabled = false;
  }
});
$('generateKey').addEventListener('click', async () => {
  const device = $('deviceId').value.trim();
  if (!device) return msg('generateMessage', 'Open this page using the GET KEY button in your Lua client so your device can be linked automatically.');
  $('generateKey').disabled = true;
  msg('generateMessage', 'Generating and saving your key…');
  $('keyResult').classList.add('hidden');
  try {
    const data = await post('/api/keys/generate', { session: taskSession, device });
    if (!data.key || !data.id) throw new Error('The server did not confirm that the key was saved.');
    $('generateKey').classList.add('hidden');
    $('keyValue').textContent = data.key;
    $('keyResult').classList.remove('hidden');
    msg('generateMessage', data.existing ? 'Your saved key was restored.' : data.activation, true);
    updateSteps(3);
  } catch (error) {
    msg('generateMessage', error.message);
  } finally {
    $('generateKey').disabled = false;
  }
});
$('copyKey').addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText($('keyValue').textContent);
    $('copyKey').textContent = 'COPIED ✓';
  } catch {
    msg('generateMessage', 'Clipboard unavailable. Copy the key manually.');
  }
});

function showView(id) {
  document.querySelectorAll('.view').forEach(view => view.classList.add('hidden'));
  $(id).classList.remove('hidden');
  document.querySelectorAll('.nav').forEach(link => link.classList.toggle('active', link.getAttribute('href') === `#${id}`));
}
document.querySelectorAll('.nav').forEach(link => link.addEventListener('click', event => {
  event.preventDefault();
  const id = link.getAttribute('href').slice(1);
  showView(id);
  if (id === 'admin' && adminToken) loadAdmin();
}));
$('login').addEventListener('click', async () => {
  try {
    const data = await post('/api/admin/login', { username: $('username').value, password: $('password').value });
    adminToken = data.session;
    $('loginPanel').classList.add('hidden');
    $('adminArea').classList.remove('hidden');
    await loadAdmin();
  } catch (error) { msg('loginMessage', error.message); }
});
$('logout').addEventListener('click', () => {
  adminToken = '';
  $('adminArea').classList.add('hidden');
  $('loginPanel').classList.remove('hidden');
  $('password').value = '';
});
async function loadAdmin() {
  try {
    const data = await api('/api/admin/overview');
    $('statTotal').textContent = data.total;
    $('statActive').textContent = data.active;
    $('statExpired').textContent = data.expired;
    $('statDevices').textContent = data.devices;
    await loadKeys();
    const config = await api('/api/admin/config');
    $('cfgTitle').value = config.config.websiteTitle;
    $('cfgTelegram').value = config.config.telegramUrl;
    $('cfgYoutube').value = config.config.youtubeUrl;
    $('cfgTgLabel').value = config.config.tasks[0].label;
    $('cfgYtLabel').value = config.config.tasks[1].label;
  } catch (error) { msg('loginMessage', error.message); }
}
async function loadKeys() {
  const data = await api(`/api/admin/keys?q=${encodeURIComponent($('searchKeys').value)}`);
  $('keyRows').innerHTML = data.keys.map(key => {
    const expired = key.expires_at && new Date(key.expires_at) <= new Date();
    const status = key.revoked_at ? 'REVOKED' : expired ? 'EXPIRED' : key.activated_at ? 'ACTIVE' : 'UNACTIVATED';
    return `<tr><td>#${key.id}</td><td>${new Date(key.created_at).toLocaleString()}</td><td>${key.expires_at ? new Date(key.expires_at).toLocaleString() : 'Starts on activation'}</td><td>${key.device || '—'}</td><td>${status}</td><td class="key-actions">${status !== 'REVOKED' ? `<button class="revoke" data-revoke="${key.id}">REVOKE</button>` : ''}<button class="delete-key" data-delete="${key.id}">DELETE</button></td></tr>`;
  }).join('') || '<tr><td colspan="6">No keys found.</td></tr>';
}
$('searchKeys').addEventListener('input', () => loadKeys().catch(error => console.error(error)));
$('keyRows').addEventListener('click', async event => {
  const revokeButton = event.target.closest('[data-revoke]');
  const deleteButton = event.target.closest('[data-delete]');
  if (revokeButton) {
    if (!confirm('Revoke this key? It will remain in the database.')) return;
    try { await post(`/api/admin/keys/${revokeButton.dataset.revoke}/revoke`, {}); await loadAdmin(); }
    catch (error) { alert(error.message); }
    return;
  }
  if (deleteButton) {
    if (!confirm(`Permanently delete key #${deleteButton.dataset.delete} and clear any device ban linked to it? This cannot be undone.`)) return;
    try {
      await api(`/api/admin/keys/${deleteButton.dataset.delete}`, { method: 'DELETE' });
      await loadAdmin();
    } catch (error) { alert(error.message); }
  }
});
$('deleteAllKeys').addEventListener('click', async () => {
  if (!confirm('PERMANENTLY RESET KEY ACCESS? This deletes every row in license_keys AND banned_devices, allowing previously blocked devices to request a new key. The key ID counter resets to 1. This cannot be undone.')) return;
  if (!confirm('FINAL CONFIRMATION: delete ALL keys and ALL device bans from the database now?')) return;
  const button = $('deleteAllKeys');
  button.disabled = true;
  try {
    const result = await api('/api/admin/keys', { method: 'DELETE' });
    await loadAdmin();
    alert(`Database reset complete. Deleted ${result.deletedKeys ?? 0} keys and ${result.deletedBannedDevices ?? 0} device bans. The key ID counter has been reset.`);
  } catch (error) {
    alert(error.message);
  } finally {
    button.disabled = false;
  }
});
$('saveConfig').addEventListener('click', async () => {
  try {
    await api('/api/admin/config', { method: 'PUT', body: JSON.stringify({ config: {
      websiteTitle: $('cfgTitle').value,
      telegramUrl: $('cfgTelegram').value,
      youtubeUrl: $('cfgYoutube').value,
      telegramLabel: $('cfgTgLabel').value,
      youtubeLabel: $('cfgYtLabel').value
    }})});
    msg('configMessage', 'Configuration saved.', true);
  } catch (error) { msg('configMessage', error.message); }
});
init();
