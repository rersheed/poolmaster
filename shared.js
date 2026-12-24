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
const drawTable = (players, extra = () => '', note) => pockets + '<div class="felt">' + [0, 1].map(i => {
  const p = players[i];
  return `<div class="side"><div class="ball" style="--c:${i ? 'var(--red)' : 'var(--yel)'}"><b>${p ? p.wins : '–'}</b></div><div class="nm">${p ? esc(p.name) : 'Open'}</div><p>${p && note ? note(p) : p ? (p.wins ? pl(p.wins, 'win') + ' in a row' : i ? 'Challenger' : 'First game') : 'Waiting for a player'}</p>${p ? extra(p, i) : ''}</div>`;
}).join('') + '</div>';

// Refresh when the shop's counter changes, plus a slow check in case the live link drops.
function watch(slug, refresh, every) {
  db.channel('pulse-' + slug).on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'pm_pulse', filter: 'slug=eq.' + slug }, refresh).subscribe();
  setInterval(() => { if (!document.hidden) refresh(); }, every);
  document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh(); });
  addEventListener('online', refresh);
}

// ---------- tournament, shared by staff and players ----------
const roundName = (c, r, one) => {
  if (r < 0) return 'Third-place match';
  const n = 2 ** (c.played - 1 - r);
  return n === 1 ? 'Final' : n === 2 ? (one ? 'Semi-final' : 'Semi-finals') : n === 4 ? (one ? 'Quarter-final' : 'Quarter-finals') : 'Round of ' + n * 2;
};
const cupNow = c => c.matches.find(m => m.id === c.now);
const cupNeed = (c, m) => m.round === c.played - 1 ? c.final_wins : c.wins;
const cupRules = c => `${pl(c.wins, 'win')} needed per match${c.final_wins !== c.wins ? ', ' + c.final_wins + ' in the final' : ''}`;
const cupTitle = c => { const m = cupNow(c), n = cupNeed(c, m); return `${esc(c.name)}, ${roundName(c, m.round, true).toLowerCase()}${n > 1 ? ', first to ' + n + ' wins' : ''}`; };
function cupTable(c, extra) {
  const m = cupNow(c), need = cupNeed(c, m);
  return drawTable([{ name: m.a, wins: m.sa, side: 'a' }, { name: m.b, wins: m.sb, side: 'b' }], extra, p => need > 1 ? pl(need - p.wins, 'more win') + ' needed' : 'One game decides');
}
function bracket(c) {
  const many = c.wins > 1 || c.final_wins > 1;
  const box = m => `<div class="m${m.id === c.now ? ' now' : ''}"><ul>${['a', 'b'].map(k => `<li class="${m[k] && m.w ? (m.w === k ? 'w' : 'l') : ''}">${many && m.a && m.b && m.sa + m.sb ? `<b>${m['s' + k]}</b>` : ''}${m[k] ? esc(m[k]) : m.w || m.round === 0 ? 'No opponent' : '&nbsp;'}</li>`).join('')}</ul></div>`;
  const rounds = Array.from({ length: c.played }, (_, r) => c.matches.filter(m => m.round === r)), third = c.matches.find(m => m.round < 0);
  return '<div class="scroll" tabindex="0" aria-label="Tournament bracket"><div class="br">' + rounds.map((ms, r) => `<div class="col"><h3>${roundName(c, r)}</h3><div>${ms.map(box).join('')}</div></div>`).join('') + '</div>' +
    (third ? `<div class="br"><div class="col" style="flex:0 1 260px"><h3>Third place</h3><div>${box(third)}</div></div></div>` : '') + '</div>';
}
const places = ['First', 'Second', 'Third'];
const champion = (c, more = '') => `<div class="champ"><div class="ball" style="--c:var(--yel)"><b>1</b></div><h2>${esc(c.winners[0])}</h2><p>Winner of ${esc(c.name)}. ${esc(c.winners[1])} came second${c.winners[2] ? ' and ' + esc(c.winners[2]) + ' third' : ''}.</p>${more}</div>`;
