// The page players open from the QR code. It only reads.
const slug = new URLSearchParams(location.search).get('shop') || POOL.shop;
let d = null, me = '', tab = new URLSearchParams(location.search).get('t') === 'cup' ? 'cup' : '';
try { me = localStorage.getItem('pool-me') || ''; } catch {}

function draw() {
  $('shop').textContent = d.shop; document.title = d.shop + ' queue';
  const c = d.cup, live = c && c.status === 'live', t = tab || (c && c.status !== 'open' ? 'cup' : 'queue');
  $('seg').hidden = false; document.querySelectorAll('#seg button').forEach(b => b.setAttribute('aria-pressed', b.dataset.s === t));
  $('cuptop').innerHTML = ''; $('cap').hidden = $('tbl').hidden = t === 'cup' || live;
  if (t === 'cup') return drawCup(c);
  if (live) { $('cuptop').innerHTML = `<h2>No queue right now</h2><p>${esc(c.name)} is being played. Regular play opens again after it.</p>`; $('body').innerHTML = ''; return; }
  $('cap').textContent = d.table.length === 2 ? 'Playing now' : d.table.length ? 'Challenger wanted' : 'The table is open';
  $('tbl').innerHTML = drawTable(d.table);
  const i = d.queue.findIndex(e => e.name === me), on = d.table.some(p => p.name === me);
  const wait = Math.max(5, Math.round((i + .5) * d.minutes / 5) * 5);
  $('body').innerHTML =
    (me ? `<div class="mine" role="status"><b>${esc(me)}: ${on ? 'you are at the table' : i < 0 ? 'not in the queue now' : i === 0 ? 'you are next' : 'number ' + (i + 1)}</b>${on ? '' : i < 0 ? 'Pay the attendant to join again.' : `About ${wait} minutes. A new priority player can make it longer.`}</div>` : '') +
    `<h2>${d.queue.length ? pl(d.queue.length, 'player') + ' waiting' : 'Nobody is waiting'}</h2><p class="small">${d.queue.length ? 'Tap your name to see your waiting time.' : 'You can play as soon as you pay.'}</p>
    <ol class="pq" style="margin-top:8px">${d.queue.map((e, k) => `<li><button data-k="${k}" aria-pressed="${e.name === me}"><b>${k + 1}</b><span>${esc(e.name)}</span>${e.kind === 'priority' ? '<small>Priority</small>' : ''}</button></li>`).join('')}</ol>
    <h2 style="margin-top:28px">To join</h2><ul class="sum"><li><span>Regular place</span><b>${N(d.price)}</b></li><li><span>Priority, go to the front</span><b>${N(d.priority)}</b></li></ul><p class="small" style="margin-top:6px">Pay the attendant.</p>`;
}
function drawCup(c) {
  if (!c) { $('cuptop').innerHTML = '<h2>No tournament now</h2><p>The next one will show here when registration opens.</p>'; $('body').innerHTML = '<a class="btn" href="results.html">See past tournaments</a>'; return; }
  const pz = places.map((n, i) => [n + ' prize', c.prizes[i]]).filter(x => x[1] > 0);
  const prizes = `<h2 style="margin-top:28px">Prizes</h2>${pz.length ? `<ul class="sum">${pz.map(x => `<li><span>${x[0]}</span><b>${N(x[1])}</b></li>`).join('')}</ul>` : '<p>No cash prizes.</p>'}<p class="small" style="margin-top:6px">Knockout. ${cupRules(c)}.</p>`;
  if (c.status === 'open') {
    const left = c.size - c.players.length;
    $('cuptop').innerHTML = `<h2>${esc(c.name)}</h2><p>${left ? `${pl(left, 'place')} left of ${c.size}. ${c.fee ? N(c.fee) + ' to enter. Pay' : 'Free to enter. Ask'} the attendant to register.` : `All ${c.size} places are taken. The draw is next.`}</p>`;
    $('body').innerHTML = `<h2>Registered players</h2>${c.players.length ? `<ol class="reg">${c.players.map(p => `<li>${esc(p.name)}</li>`).join('')}</ol>` : '<p>Nobody yet.</p>'}${prizes}`;
  } else {
    $('cuptop').innerHTML = c.status === 'live' ? `<p class="cap">${cupTitle(c)}</p><div class="rail">${cupTable(c)}</div>` : champion(c);
    $('body').innerHTML = `<h2>Bracket</h2><div style="margin-top:10px">${bracket(c)}</div><p style="margin-top:14px"><a class="btn" href="results.html">Print or download</a></p>${prizes}`;
  }
}
async function load() {
  try {
    const r = await call('pm_public', { p_slug: slug });
    $('off').hidden = true;
    if (!r) { $('cap').textContent = 'This shop was not found. Scan the code on the wall again.'; return; }
    d = r; draw();
  } catch { $('off').hidden = false; if (!d) $('cap').textContent = 'Could not load the queue. Trying again soon.'; }
}
$('seg').onclick = e => { const b = e.target.closest('button'); if (b && d) { tab = b.dataset.s; draw(); } };
$('body').onclick = e => {
  const b = e.target.closest('[data-k]'); if (!b) return;
  const n = d.queue[+b.dataset.k].name; me = me === n ? '' : n;
  try { localStorage.setItem('pool-me', me); } catch {}
  draw();
};
load(); watch(slug, load, 30000);
