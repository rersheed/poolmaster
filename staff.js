// Attendant and owner screens. The database checks every price and permission again.
let shop = null, s = null, r = null, view = 'table', busy = false, moving = 0, sure = '', day = null, watching = false, asked = 0;
const show = v => { for (const x of ['login', 'work', 'owner']) $(x).hidden = x !== v; };

function drawWork() {
  const full = s.table.length === 2;
  $('tbl').innerHTML = drawTable(s.table, (p, i) =>
    (full ? `<button class="go" data-win="${i}">${esc(p.name)} won</button>` : '') +
    (!p.wins ? `<button class="ghost" data-ref="${p.id}">${sure === 'r' + p.id ? 'Confirm refund ' + N(p.paid) : 'Refund'}</button>` : `<button class="ghost" data-leave="${p.id}">${sure === 'l' + p.id ? 'Confirm: he is leaving' : 'Leaves'}</button>`));
  $('acts').innerHTML = s.undo ? `<button class="ghost" data-undo="${s.undo.id}">${sure === 'u' ? `Confirm: undo ${esc(s.undo.winner)} beat ${esc(s.undo.loser)}` : 'Undo last result'}</button>` : '';
  $('l-r').textContent = 'Regular ' + N(s.price); $('l-p').textContent = 'Priority ' + N(s.priority); price();
  $('known').innerHTML = s.names.map(n => `<option value="${esc(n)}">`).join('');
  $('qh').textContent = s.queue.length ? pl(s.queue.length, 'player') + ' waiting' : 'Nobody is waiting';
  $('qn').textContent = `The next priority costs ${N(s.priority)} and goes to the front.`;
  $('queue').innerHTML = s.queue.map((e, i) => `<li><b>${i + 1}</b><span><strong>${esc(e.name)}</strong>${e.kind === 'priority' ? `<span class="tag">Priority ${N(e.paid)}</span>` : ''}</span>` +
    (moving === e.id && i ? `<span class="ask">${esc(e.name)} adds ${N(s.priority - e.paid)}, making ${N(s.priority)}<span class="bt" style="margin-top:6px"><button class="go" data-up="cash">Cash</button><button class="go" data-up="transfer">Transfer</button><button data-up="">Cancel</button></span></span>`
      : `<span class="bt">${i ? `<button data-mv="${e.id}">Move up</button>` : ''}<button data-ref="${e.id}">${sure === 'r' + e.id ? 'Confirm refund ' + N(e.paid) : 'Refund'}</button></span>`) + '</li>').join('');
}
const price = () => { if (s) $('addb').textContent = `Collect ${N($('k-p').checked ? s.priority : s.price)} and add`; };

function drawOwner() {
  const c = r.counts[0], mx = Math.max(1, ...r.week.map(x => x.total)), e = r.entries, isToday = r.day === r.today;
  const nice = (x, o) => new Date(x + 'T12:00:00').toLocaleDateString('en-GB', o);
  const names = { lost: 'Played and lost', table: 'On the table now', waiting: 'Still waiting', left: 'Won, then left', refunded: 'Refunded' };
  const keep = document.activeElement && ['s-price', 's-step'].includes(document.activeElement.id);
  if (keep) return;
  $('owner').innerHTML = `<div class="hall"><div class="in"><div class="bt" style="align-items:center"><button class="ghost" data-day="-1">Day before</button><button class="ghost" data-day="1" ${isToday ? 'disabled' : ''}>Day after</button></div>
    <p style="margin-top:14px">Taken ${isToday ? 'today' : 'on ' + nice(r.day, { weekday: 'long', day: 'numeric', month: 'long' })}, after refunds</p><p class="big">${N(r.total)}</p>
    <div class="facts">${[[N(r.cash), 'cash'], [N(r.transfer), 'transfer'], [N(r.priority), 'of it from priority'], [N(r.refunds), 'refunded'], [r.games, 'games']].map(x => `<div><b>${x[0]}</b><span>${x[1]}</span></div>`).join('')}</div></div></div>
  <div class="in pad two"><div class="stack">
    <section><h2>Does the cash match?</h2>${c ? `<p style="font-weight:700;margin-top:6px" class="${c.amount !== c.expected ? 'bad' : ''}">${c.amount === c.expected ? 'Yes. ' + N(c.amount) + ' counted.' : N(Math.abs(c.amount - c.expected)) + (c.amount < c.expected ? ' missing.' : ' too much.') + ' Counted ' + N(c.amount) + ', expected ' + N(c.expected) + '.'}</p><p class="small">${esc(c.who)} counted at ${tm(c.at)}${r.counts.length > 1 ? ', the last of ' + r.counts.length + ' counts' : ''}.</p>` : `<p>The attendant has not sent a count. He should have ${N(r.cash)}.</p>`}</section>
    <section><h2>Where every entry went</h2><ul class="sum">${Object.keys(names).filter(k => e[k]).map(k => `<li><span>${names[k]}</span><b>${e[k]}</b></li>`).join('') || '<li>No entries on this day.</li>'}</ul></section>
    <section><h2>Games to ask about</h2><p class="small">Over 25 minutes. A game may have been played but not recorded.</p><ul class="log">${r.slow.map(g => `<li><b>${tm(g.at)}</b><span>${esc(g.w)} against ${esc(g.l)}: ${g.min} minutes</span></li>`).join('') || '<li><span></span><span>None.</span></li>'}</ul></section>
    <section><h2>Prices</h2><form id="sf"><label class="f">Entry (₦)<input id="s-price" type="number" min="0" max="100000" step="50" value="${r.price}" required></label><label class="f">Added for each priority step (₦)<input id="s-step" type="number" min="0" max="100000" step="50" value="${r.step}" required></label><button>Save prices</button><p id="sm" role="status"></p></form></section></div>
  <div class="stack"><section><h2>Seven days</h2><p class="small">${N(r.week.reduce((a, x) => a + x.total, 0))} in total</p><ul class="week" style="margin-top:8px">${r.week.map(x => `<li><span>${nice(x.day, { weekday: 'short' })}</span><i style="width:${Math.max(0, x.total) / mx * 100}%"></i><span>${N(x.total)}</span></li>`).join('')}</ul></section>
    <section><h2>Activity</h2><ul class="log">${r.log.map(a => `<li><b>${tm(a.at)}</b><span class="${a.flag ? 'bad' : ''}">${esc(a.what)}<span class="small"> · ${esc(a.who)}</span></span></li>`).join('') || '<li><span></span><span>Nothing recorded.</span></li>'}</ul></section></div></div>`;
}

async function load() {
  if (!shop) return;
  const me = ++asked;
  try {
    if (view === 'owner') { const x = await call('pm_report', { p_shop: shop.id, p_day: day }); if (me !== asked) return; r = x; drawOwner(); }
    else { const x = await call('pm_state', { p_shop: shop.id }); if (me !== asked) return; s = x; drawWork(); }
    $('off').hidden = true;
  } catch (e) { if (e.net) $('off').hidden = false; else $('msg').textContent = e.message; }
}
// Every change goes through here: one at a time, then reload what really happened.
async function act(fn, args, where = 'msg') {
  if (busy) return false; busy = true; document.body.style.cursor = 'progress'; let ok = false;
  try { $(where).textContent = await call(fn, { p_shop: shop.id, ...args }); ok = true; }
  catch (e) { $(where).textContent = e.net ? 'No answer from the network. Check the screen below before you try again.' : e.message; }
  busy = false; document.body.style.cursor = ''; moving = 0; sure = ''; await load(); return ok;
}
const twice = (k, go) => { if (sure === k) go(); else { sure = k; moving = 0; drawWork(); } };
function tap(e) {
  const b = e.target.closest('button'); if (!b || busy) return; const d = b.dataset;
  if (d.win) { const w = +d.win; act('pm_win', { p_winner: s.table[w].id, p_loser: s.table[1 - w].id }); }
  else if (d.ref) twice('r' + d.ref, () => act('pm_refund', { p_entry: +d.ref }));
  else if (d.leave) twice('l' + d.leave, () => act('pm_leave', { p_entry: +d.leave }));
  else if (d.undo) twice('u', () => act('pm_undo_win', { p_game: +d.undo }));
  else if (d.mv) { moving = +d.mv; sure = ''; drawWork(); }
  else if ('up' in d) { const q = s.queue.find(x => x.id === moving); if (d.up && q) act('pm_move_up', { p_entry: q.id, p_how: d.up, p_amount: s.priority - q.paid }); else { moving = 0; drawWork(); } }
}
$('tbl').onclick = $('acts').onclick = $('queue').onclick = tap;
$('k-r').onchange = $('k-p').onchange = price;
$('add').onsubmit = async e => {
  e.preventDefault(); if (busy || !s) return; $('err').textContent = ''; const pr = $('k-p').checked;
  const f = e.target; $('addb').disabled = true;
  const ok = await act('pm_join', { p_name: $('name').value, p_kind: pr ? 'priority' : 'regular', p_how: $('h-t').checked ? 'transfer' : 'cash', p_amount: pr ? s.priority : s.price }, 'err');
  $('addb').disabled = false; if (ok) { $('msg').textContent = $('err').textContent; $('err').textContent = ''; f.reset(); price(); }
};
$('cf').onsubmit = async e => { e.preventDefault(); const v = $('cash').value.replace(/[^\d]/g, ''); if (!v) { $('cm').textContent = 'Enter the cash you counted.'; return; } if (await act('pm_count_cash', { p_amount: +v }, 'cm')) e.target.reset(); };
$('owner').onclick = e => { const b = e.target.closest('[data-day]'); if (b) { const x = new Date(r.day + 'T12:00:00Z'); x.setUTCDate(x.getUTCDate() + +b.dataset.day); day = x.toISOString().slice(0, 10); if (day >= r.today) day = null; load(); } };
$('owner').addEventListener('submit', async e => { e.preventDefault(); document.activeElement.blur(); const a = { p_price: +$('s-price').value, p_step: +$('s-step').value }; if (busy) return; busy = true; let t; try { t = await call('pm_settings', { p_shop: shop.id, ...a }); } catch (x) { t = x.net ? 'No network. Not saved.' : x.message; } busy = false; await load(); $('sm').textContent = t; });
function go(v) { view = v; show(v === 'owner' ? 'owner' : 'work'); $('t-table').setAttribute('aria-pressed', v === 'table'); $('t-owner').setAttribute('aria-pressed', v === 'owner'); load(); }
$('t-table').onclick = () => go('table'); $('t-owner').onclick = () => { day = null; go('owner'); };
$('out').onclick = async () => { await db.auth.signOut({ scope: 'local' }); location.reload(); };

async function enter() {
  const { data } = await db.auth.getSession(); $('out').hidden = !data.session;
  if (!data.session) { show('login'); return; }
  let mine; try { mine = await call('pm_me'); } catch { $('off').hidden = false; setTimeout(enter, 5000); return; }
  $('off').hidden = true;
  shop = mine.find(x => x.slug === POOL.shop) || mine[0];
  if (!shop) { show('login'); $('le').textContent = 'This account has not been added to a shop yet.'; return; }
  $('shop').textContent = shop.shop; $('t-table').hidden = $('t-owner').hidden = shop.role !== 'owner';
  go('table'); if (!watching) { watching = true; watch(shop.slug, () => { if (!busy) load(); }, 20000); }
}
$('lf').onsubmit = async e => {
  e.preventDefault(); $('le').textContent = ''; $('lb').disabled = true;
  const { error } = await db.auth.signInWithPassword({ email: $('em').value.trim(), password: $('pw').value });
  $('lb').disabled = false; $('pw').value = '';
  if (error) $('le').textContent = error.status === 400 ? 'Wrong email or password.' : 'Could not log in. Check the network and try again.'; else enter();
};
enter();
