// The page players open from the QR code. It only reads.
const slug = new URLSearchParams(location.search).get('shop') || POOL.shop;
let d = null, me = '';
try { me = localStorage.getItem('pool-me') || ''; } catch {}

function draw() {
  $('shop').textContent = d.shop; document.title = d.shop + ' queue';
  $('cap').textContent = d.table.length === 2 ? 'Playing now' : d.table.length ? 'Challenger wanted' : 'The table is open';
  $('tbl').hidden = false; $('tbl').innerHTML = drawTable(d.table);
  const i = d.queue.findIndex(e => e.name === me), on = d.table.some(p => p.name === me);
  const wait = Math.max(5, Math.round((i + .5) * d.minutes / 5) * 5);
  $('body').innerHTML =
    (me ? `<div class="mine" role="status"><b>${esc(me)}: ${on ? 'you are at the table' : i < 0 ? 'not in the queue now' : i === 0 ? 'you are next' : 'number ' + (i + 1)}</b>${on ? '' : i < 0 ? 'Pay the attendant to join again.' : `About ${wait} minutes. A new priority player can make it longer.`}</div>` : '') +
    `<h2>${d.queue.length ? pl(d.queue.length, 'player') + ' waiting' : 'Nobody is waiting'}</h2><p class="small">${d.queue.length ? 'Tap your name to see your waiting time.' : 'You can play as soon as you pay.'}</p>
    <ol class="pq" style="margin-top:8px">${d.queue.map((e, k) => `<li><button data-k="${k}" aria-pressed="${e.name === me}"><b>${k + 1}</b><span>${esc(e.name)}</span>${e.kind === 'priority' ? '<small>Priority</small>' : ''}</button></li>`).join('')}</ol>
    <h2 style="margin-top:28px">To join</h2><ul class="sum"><li><span>Regular place</span><b>${N(d.price)}</b></li><li><span>Priority, go to the front</span><b>${N(d.priority)}</b></li></ul><p class="small" style="margin-top:6px">Pay the attendant.</p>`;
}
async function load() {
  try {
    const r = await call('pm_public', { p_slug: slug });
    $('off').hidden = true;
    if (!r) { $('cap').textContent = 'This shop was not found. Scan the code on the wall again.'; return; }
    d = r; draw();
  } catch { $('off').hidden = false; if (!d) $('cap').textContent = 'Could not load the queue. Trying again soon.'; }
}
$('body').onclick = e => {
  const b = e.target.closest('[data-k]'); if (!b) return;
  const n = d.queue[+b.dataset.k].name; me = me === n ? '' : n;
  try { localStorage.setItem('pool-me', me); } catch {}
  draw();
};
load(); watch(slug, load, 30000);
