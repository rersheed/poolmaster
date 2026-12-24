// Attendant and owner screens. The database checks every price and permission again.
let shop = null, s = null, r = null, view = 'table', busy = false, moving = 0, sure = '', day = null, watching = false, asked = 0, editing = false, code = '';
const show = v => { for (const x of ['login', 'work', 'cup', 'qr', 'owner']) $(x).hidden = x !== v; };

function drawWork() {
  const full = s.table.length === 2, live = s.cup && s.cup.status === 'live';
  $('closed').hidden = !live; $('adds').hidden = $('qwrap').hidden = live;
  if (live) { $('tbl').innerHTML = cupTable(s.cup); $('acts').innerHTML = ''; $('msg').textContent = s.cup.name + ' is being played.'; return; }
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
    <div class="facts">${[[N(r.cash), 'cash'], [N(r.transfer), 'transfer'], [N(r.priority), 'of it from priority'], ...(r.cup || r.prizes ? [[N(r.cup), 'of it from tournaments'], [N(r.prizes), 'prizes paid out']] : []), [N(r.refunds), 'refunded'], [r.games, 'regular games']].map(x => `<div><b>${x[0]}</b><span>${x[1]}</span></div>`).join('')}</div></div></div>
  <div class="in pad two"><div class="stack">
    <section><h2>Does the cash match?</h2>${c ? `<p style="font-weight:700;margin-top:6px" class="${c.amount !== c.expected ? 'bad' : ''}">${c.amount === c.expected ? 'Yes. ' + N(c.amount) + ' counted.' : N(Math.abs(c.amount - c.expected)) + (c.amount < c.expected ? ' missing.' : ' too much.') + ' Counted ' + N(c.amount) + ', expected ' + N(c.expected) + '.'}</p><p class="small">${esc(c.who)} counted at ${tm(c.at)}${r.counts.length > 1 ? ', the last of ' + r.counts.length + ' counts' : ''}.</p>` : `<p>The attendant has not sent a count. He should have ${N(r.drawer)}.</p>`}${r.prizes ? '<p class="small">Prizes already paid in cash are taken off the expected amount.</p>' : ''}</section>
    <section><h2>Where every entry went</h2><ul class="sum">${Object.keys(names).filter(k => e[k]).map(k => `<li><span>${names[k]}</span><b>${e[k]}</b></li>`).join('') || '<li>No entries on this day.</li>'}</ul></section>
    <section><h2>Games to ask about</h2><p class="small">Over 25 minutes. A game may have been played but not recorded.</p><ul class="log">${r.slow.map(g => `<li><b>${tm(g.at)}</b><span>${esc(g.w)} against ${esc(g.l)}: ${g.min} minutes</span></li>`).join('') || '<li><span></span><span>None.</span></li>'}</ul></section>
    <section><h2>Prices</h2><p class="small">You can change these any day. They apply to the next player.</p><form id="sf"><label class="f">Entry (₦)<input id="s-price" type="number" min="0" max="100000" step="50" value="${r.price}" required></label><label class="f">Added for each priority step (₦)<input id="s-step" type="number" min="0" max="100000" step="50" value="${r.step}" required></label><button>Save prices</button><p id="sm" role="status"></p></form></section></div>
  <div class="stack"><section><h2>Seven days</h2><p class="small">${N(r.week.reduce((a, x) => a + x.total, 0))} in total</p><ul class="week" style="margin-top:8px">${r.week.map(x => `<li><span>${nice(x.day, { weekday: 'short' })}</span><i style="width:${Math.max(0, x.total) / mx * 100}%"></i><span>${N(x.total)}</span></li>`).join('')}</ul></section>
    <section><h2>Activity</h2><ul class="log">${r.log.map(a => `<li><b>${tm(a.at)}</b><span class="${a.flag ? 'bad' : ''}">${esc(a.what)}<span class="small"> · ${esc(a.who)}</span></span></li>`).join('') || '<li><span></span><span>Nothing recorded.</span></li>'}</ul></section></div></div>`;
}

const ballColours = ['#ffd02e', '#1b3f9c', '#c81e2b', '#5a2d82', '#e8641b', '#1c7a45', '#7a1f2b', '#15181b'];
function drawCup() {
  const c = s.cup, st = c ? c.status : '', boss = shop.role === 'owner'; let top = '', acts = '';
  if (st !== 'open') editing = false;
  if (!c) top = `<h2>No tournament running</h2><p>${boss ? 'Set one up below. Regular play goes on until the draw, then the queue closes.' : 'To set up a tournament, log in as the owner. It will show here when registration opens.'}</p>`;
  else if (st === 'open') {
    const pz = c.prizes.filter(x => x > 0).map(N), z = s.closing;
    top = `<h2>${esc(c.name)}</h2><p>${c.players.length} of ${c.size} places taken. ${c.fee ? N(c.fee) : 'Free'} to enter. ${pz.length ? 'Prizes: ' + pz.join(', ') : 'No cash prizes'}. ${cupRules(c)}.</p>
      <ul class="slots">${Array.from({ length: c.size }, (_, i) => { const p = c.players[i]; return `<li class="${p ? '' : 'open'}"><div class="ball" style="--c:${ballColours[i % 8]}"><b>${i + 1}</b></div><strong>${p ? esc(p.name) : 'Open'}</strong>${p ? `<button class="ghost" data-out="${p.id}">${sure === 'o' + p.id ? (c.fee ? 'Confirm ' + N(c.fee) + ' back' : 'Confirm: remove') : c.fee ? 'Refund' : 'Remove'}</button>` : ''}</li>`; }).join('')}</ul>`;
    acts = `<button class="go" data-do="draw" ${c.players.length < 2 ? 'disabled' : ''}>${sure === 'draw' ? (z.n ? `Confirm: close queue, refund ${N(z.sum)} to ${pl(z.n, 'player')}` : 'Confirm the draw') : 'Make the draw'}</button>` +
      (boss ? `<button class="ghost" data-do="edit">Change settings</button><button class="ghost" data-do="cancel">${sure === 'cancel' ? 'Confirm: cancel and refund everyone' : 'Cancel tournament'}</button>` : '');
  } else if (st === 'live') {
    const m = cupNow(c), many = cupNeed(c, m) > 1;
    top = `<p class="cap">${cupTitle(c)}</p><div class="rail">${cupTable(c, p => `<button class="go" data-side="${p.side}">${esc(p.name)} won${many ? ' this game' : ''}</button>`)}</div>`;
  } else {
    const due = [0, 1, 2].filter(i => c.prizes[i] > 0 && c.winners[i] && !c.paid.includes(i + 1));
    top = champion(c, `<span class="bt">${due.map(i => `<button class="go" data-prize="${i + 1}">${sure === 'p' + (i + 1) ? 'Confirm: ' : 'Pay '}${esc(c.winners[i])} ${N(c.prizes[i])} cash</button>`).join('')}<button class="ghost" data-do="close" ${due.length ? 'disabled' : ''}>Close tournament</button></span>`);
  }
  if ((st === 'live' && c.matches.some(m => m.sa + m.sb)) || (st === 'done' && !c.paid.length)) acts = `<button class="ghost" data-do="undo">${sure === 'cu' ? 'Confirm: undo last result' : 'Undo last result'}</button>`;
  if (st === 'live' && !c.matches.some(m => m.sa + m.sb)) acts = `<button class="ghost" data-do="shuffle">${sure === 'shuffle' ? 'Confirm: make a new draw' : 'Reshuffle the draw'}</button>`;
  $('ctop').innerHTML = top; $('cacts').innerHTML = acts + `<a class="btn plain" href="results.html">${st === 'live' || st === 'done' ? 'Print or download' : 'Past tournaments'}</a>`;
  $('cset').hidden = !(boss && (!c || editing)); $('csh').textContent = c ? 'Change tournament settings' : 'Set up a tournament'; $('csb').textContent = c ? 'Save settings' : 'Open registration'; $('csx').hidden = !c; $('c-fee').disabled = !!(c && c.players.length); sums();
  $('creg').hidden = st !== 'open' || editing || c.players.length >= c.size; if (c) $('crb').textContent = c.fee ? `Collect ${N(c.fee)} and register` : 'Register';
  $('known').innerHTML = s.names.map(n => `<option value="${esc(n)}">`).join('');
  $('cbr').hidden = st !== 'live' && st !== 'done'; if (!$('cbr').hidden) $('cbr').innerHTML = `<h2>Bracket</h2>${st === 'live' ? '<p class="small">If a player does not show up, tap his opponent as the winner.</p>' : ''}<div style="margin-top:10px">${bracket(c)}</div>`;
}
// The pictures are made for this site's address. If the site moves, make qr-queue.svg and qr-tournament.svg again.
function drawQr() {
  const c = s.cup, k = code || (c ? 'cup' : 'queue'), link = 'https://rersheed.github.io/poolmaster/' + (k === 'cup' ? '?t=cup' : '');
  document.querySelectorAll('#qseg button').forEach(b => b.setAttribute('aria-pressed', b.dataset.q === k));
  $('qt').textContent = k === 'cup' ? (c ? c.name : 'Tournament') : shop.shop;
  $('qp').textContent = k === 'cup' ? 'Scan to see the players, matches and results.' : 'Scan to see the queue and your waiting time.';
  const src = k === 'cup' ? 'qr-tournament.svg' : 'qr-queue.svg'; if ($('qi').getAttribute('src') !== src) $('qi').src = src;
  $('ql').textContent = link;
  $('qw').href = 'https://wa.me/?text=' + encodeURIComponent((k === 'cup' ? `${c ? c.name : 'Tournament'} at ${shop.shop}. Follow the matches here: ` : `${shop.shop}. See the queue here: `) + link);
}
const num = i => Math.max(0, Math.round(+$(i).value) || 0);
function sums() {
  const n = 2 ** num('c-rounds'), into = n * num('c-fee'), out = num('c-p1') + num('c-p2') + (n > 2 ? num('c-p3') : 0), k = into - out;
  $('csum').textContent = `With all ${n} places filled: ${N(into)} in entry fees, ${N(out)} in prizes. The shop ${k < 0 ? 'adds ' + N(-k) : 'keeps ' + N(k)}.`;
}
async function load() {
  if (!shop) return;
  const me = ++asked;
  try {
    if (view === 'owner') { const x = await call('pm_report', { p_shop: shop.id, p_day: day }); if (me !== asked) return; r = x; drawOwner(); }
    else { const x = await call('pm_state', { p_shop: shop.id }); if (me !== asked) return; s = x; redraw(); }
    $('off').hidden = true;
  } catch (e) { if (e.net) $('off').hidden = false; else $(view === 'cup' ? 'cmsg' : view === 'qr' ? 'qp' : 'msg').textContent = e.message; }
}
const redraw = () => view === 'cup' ? drawCup() : view === 'qr' ? drawQr() : drawWork();
// Every change goes through here: one at a time, then reload what really happened.
async function act(fn, args, where = 'msg') {
  if (busy) return false; busy = true; document.body.style.cursor = 'progress'; let ok = false;
  try { $(where).textContent = await call(fn, { p_shop: shop.id, ...args }); ok = true; }
  catch (e) { $(where).textContent = e.net ? 'No answer from the network. Check the screen below before you try again.' : e.message; }
  busy = false; document.body.style.cursor = ''; moving = 0; sure = ''; await load(); return ok;
}
const twice = (k, go) => { if (sure === k) go(); else { sure = k; moving = 0; redraw(); } };
function tap(e) {
  const b = e.target.closest('button'); if (!b || busy) return; const d = b.dataset;
  if (d.win) { const w = +d.win; act('pm_win', { p_winner: s.table[w].id, p_loser: s.table[1 - w].id }); }
  else if (d.ref) twice('r' + d.ref, () => act('pm_refund', { p_entry: +d.ref }));
  else if (d.leave) twice('l' + d.leave, () => act('pm_leave', { p_entry: +d.leave }));
  else if (d.undo) twice('u', () => act('pm_undo_win', { p_game: +d.undo }));
  else if (d.mv) { moving = +d.mv; sure = ''; drawWork(); }
  else if ('up' in d) { const q = s.queue.find(x => x.id === moving); if (d.up && q) act('pm_move_up', { p_entry: q.id, p_how: d.up, p_amount: s.priority - q.paid }); else { moving = 0; drawWork(); } }
}
$('cup').onclick = e => {
  const b = e.target.closest('button'); if (!b || busy || !s) return; const d = b.dataset, c = s.cup, a = (f, x = {}) => act(f, x, 'cmsg');
  if (d.side) { const m = cupNow(c); a('pm_cup_win', { p_match: m.id, p_side: d.side, p_played: m.sa + m.sb }); }
  else if (d.out) twice('o' + d.out, () => a('pm_cup_refund', { p_player: +d.out }));
  else if (d.prize) twice('p' + d.prize, () => a('pm_cup_prize', { p_place: +d.prize }));
  else if (d.do === 'draw') twice('draw', () => a('pm_cup_draw', { p_refund: s.closing.sum }));
  else if (d.do === 'shuffle') twice('shuffle', () => a('pm_cup_shuffle'));
  else if (d.do === 'undo') twice('cu', () => a('pm_cup_undo'));
  else if (d.do === 'cancel') twice('cancel', () => a('pm_cup_cancel'));
  else if (d.do === 'close') a('pm_cup_close');
  else if (d.do === 'edit') {
    editing = true; sure = ''; $('cse').textContent = '';
    for (const [k, v] of [['name', c.name], ['rounds', c.rounds], ['wins', c.wins], ['final', c.final_wins === c.wins ? 0 : c.final_wins], ['fee', c.fee], ['p1', c.prizes[0]], ['p2', c.prizes[1]], ['p3', c.prizes[2]]]) $('c-' + k).value = v;
    drawCup(); $('cset').scrollIntoView();
  }
};
$('csx').onclick = e => { e.stopPropagation(); editing = false; drawCup(); };
$('csf').oninput = () => { $('cse').textContent = ''; sums(); };
$('csf').onsubmit = async e => {
  e.preventDefault(); if (busy || !s) return;
  const ok = await act('pm_cup_save', { p_name: $('c-name').value, p_rounds: num('c-rounds'), p_fee: num('c-fee'), p_p1: num('c-p1'), p_p2: num('c-p2'), p_p3: num('c-p3'), p_wins: num('c-wins'), p_final: num('c-final') || num('c-wins') }, 'cse');
  if (ok) { $('cmsg').textContent = $('cse').textContent; $('cse').textContent = ''; editing = false; drawCup(); scrollTo(0, 0); }
};
$('crf').onsubmit = async e => {
  e.preventDefault(); if (busy || !s || !s.cup) return; const f = e.target;
  if (await act('pm_cup_join', { p_name: $('c-player').value, p_how: $('ch-t').checked ? 'transfer' : 'cash', p_amount: s.cup.fee }, 'cre')) { $('cmsg').textContent = $('cre').textContent; $('cre').textContent = ''; f.reset(); }
};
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
function go(v) { view = v; editing = false; sure = ''; show(v === 'table' ? 'work' : v); $('t-cup').setAttribute('aria-pressed', v === 'cup'); $('t-qr').setAttribute('aria-pressed', v === 'qr'); $('t-table').setAttribute('aria-pressed', v === 'table'); $('t-owner').setAttribute('aria-pressed', v === 'owner'); load(); }
$('t-table').onclick = () => go('table'); $('t-qr').onclick = () => go('qr'); $('qseg').onclick = e => { const b = e.target.closest('button'); if (b && s) { code = b.dataset.q; drawQr(); } };
$('t-cup').onclick = $('tocup').onclick = () => go('cup'); $('t-owner').onclick = () => { day = null; go('owner'); };
$('out').onclick = async () => { await db.auth.signOut({ scope: 'local' }); location.reload(); };

async function enter() {
  const { data } = await db.auth.getSession(); $('out').hidden = !data.session;
  if (!data.session) { show('login'); return; }
  let mine; try { mine = await call('pm_me'); } catch { $('off').hidden = false; setTimeout(enter, 5000); return; }
  $('off').hidden = true;
  shop = mine.find(x => x.slug === POOL.shop) || mine[0];
  if (!shop) { show('login'); $('le').textContent = 'This account has not been added to a shop yet.'; return; }
  $('shop').textContent = shop.shop; $('t-table').hidden = $('t-cup').hidden = $('t-qr').hidden = false; $('t-owner').hidden = shop.role !== 'owner';
  go('table'); if (!watching) { watching = true; watch(shop.slug, () => { if (!busy) load(); }, 20000); }
}
$('lf').onsubmit = async e => {
  e.preventDefault(); $('le').textContent = ''; $('lb').disabled = true;
  const { error } = await db.auth.signInWithPassword({ email: $('em').value.trim(), password: $('pw').value });
  $('lb').disabled = false; $('pw').value = '';
  if (error) $('le').textContent = error.status === 400 ? 'Wrong email or password.' : 'Could not log in. Check the network and try again.'; else enter();
};
enter();
