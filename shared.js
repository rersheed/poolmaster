// Used by both pages.
const $ = i => document.getElementById(i);
const esc = s => String(s).replace(/[&<>"']/g, c => '&#' + c.charCodeAt() + ';');
const N = n => (n < 0 ? '-' : '') + '₦' + Math.abs(Number(n)).toLocaleString('en-NG');
const pl = (n, w) => n + ' ' + w + (Number(n) === 1 ? '' : 's');
const tm = t => new Date(t).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Lagos' });
const db = supabase.createClient(POOL.url, POOL.key);

// Runs a database function. Gives up after 12 seconds so a bad network never leaves a button stuck.
async function call(fn, args = {}) {
  const stop = new AbortController(), t = setTimeout(() => stop.abort(), 12000);
  try {
    const { data, error } = await db.rpc(fn, args).abortSignal(stop.signal);
    if (error) throw Object.assign(new Error(error.message), { net: !error.code || error.code === '20' });
    return data;
  } finally { clearTimeout(t); }
}

const pockets = ['left:-2px;top:-2px', 'left:calc(50% - 14px);top:-6px', 'right:-2px;top:-2px', 'left:-2px;bottom:-2px', 'left:calc(50% - 14px);bottom:-6px', 'right:-2px;bottom:-2px'].map(s => `<i class="pk" style="${s}"></i>`).join('');
// players: 0 to 2 people. extra(player, index) returns buttons for the staff page.
const drawTable = (players, extra = () => '') => pockets + '<div class="felt">' + [0, 1].map(i => {
  const p = players[i];
  return `<div class="side"><div class="ball" style="--c:${i ? 'var(--red)' : 'var(--yel)'}"><b>${p ? p.wins : '–'}</b></div><div class="nm">${p ? esc(p.name) : 'Open'}</div><p>${p ? (p.wins ? pl(p.wins, 'win') + ' in a row' : i ? 'Challenger' : 'First game') : 'Waiting for a player'}</p>${p ? extra(p, i) : ''}</div>`;
}).join('') + '</div>';

// Refresh when the shop's counter changes, plus a slow check in case the live link drops.
function watch(slug, refresh, every) {
  db.channel('pulse-' + slug).on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'pm_pulse', filter: 'slug=eq.' + slug }, refresh).subscribe();
  setInterval(() => { if (!document.hidden) refresh(); }, every);
  document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });
  addEventListener('online', refresh);
}
