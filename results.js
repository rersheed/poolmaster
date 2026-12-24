// A sheet with the whole tournament, for printing or saving as PDF. Anyone can open it.
const q = new URLSearchParams(location.search), slug = q.get('shop') || POOL.shop;
let id = +q.get('id') || null, r = null;
const day = t => new Date(t).toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Africa/Lagos' });

function draw() {
  const c = r.cup; $('shop').textContent = r.shop;
  $('pick').innerHTML = r.all.map(x => `<option value="${x.id}">${esc(x.name)}, ${new Date(x.at).toLocaleDateString('en-GB', { timeZone: 'Africa/Lagos' })}</option>`).join('');
  $('print').disabled = !c;
  if (!c) { $('paper').innerHTML = '<div class="in pad"><p>There is no tournament to show yet.</p></div>'; return; }
  $('pick').value = c.id; document.title = c.name + ', ' + r.shop;
  const head = right => `<div class="top"><div><h1>${esc(c.name)}</h1><p>${esc(r.shop)}, ${day(c.at)}</p></div><div class="win">${right}</div></div>`;
  if (!c.matches.length) { $('paper').innerHTML = `<div class="sheet">${head(`<p>${pl(c.players.length, 'player')}. The draw has not been made.</p>`)}<ol class="list">${c.players.map(p => `<li>${esc(p)}</li>`).join('')}</ol></div>`; return; }
  const f = c.matches.find(m => m.round === c.played - 1), t = c.matches.find(m => m.round < 0), over = f.w;
  const right = over ? `<p>Winner</p><b>${esc(f[f.w])}</b><p>Second: ${esc(f[f.w === 'a' ? 'b' : 'a'])}${t && t.w ? '. Third: ' + esc(t[t.w]) : ''}</p>` : `<p>${pl(c.matches.filter(m => m.a && m.b && m.w).length, 'match').replace('matchs', 'matches')} played so far</p>`;
  const played = c.matches.filter(m => m.at).sort((a, b) => a.at < b.at ? -1 : 1);
  $('paper').innerHTML = `<div class="sheet"><div class="p1 ${c.played < 5 ? 'few' : ''} ${c.played < 3 ? 'short' : ''}">${head(right)}${bracket(c).replace('<div class="scroll" tabindex="0" aria-label="Tournament bracket">', '').replace(/<\/div>$/, '').replace('<div class="br"><div class="col" style="flex:0 1 260px">', '<div class="br third"><div class="col" style="flex:0 1 260px">')}</div>
    ${played.length ? `<div>${head(`<p>Every match, in the order it finished</p>`)}<table><thead><tr><th>No.</th><th>Time</th><th>Round</th><th>Winner</th><th>Score</th><th>Loser</th></tr></thead><tbody>${played.map((m, i) => { const w = m.sa === m.sb || !m.w ? (m.sa >= m.sb ? 'a' : 'b') : m.w, l = w === 'a' ? 'b' : 'a'; return `<tr><td>${i + 1}</td><td>${tm(m.at)}</td><td>${roundName(c, m.round, true)}</td><td><b>${esc(m[w])}</b>${m.w ? '' : ' (still playing)'}</td><td class="s">${m['s' + w]}–${m['s' + l]}</td><td>${esc(m[l])}</td></tr>`; }).join('')}</tbody></table></div>` : ''}</div>`;
}
async function load() {
  try { r = await call('pm_result', { p_slug: slug, p_cup: id }); $('off').hidden = true; draw(); }
  catch (e) { if (e.net) $('off').hidden = false; else $('note').textContent = e.message; }
}
$('pick').onchange = () => { id = +$('pick').value; load(); };
$('back').onclick = () => { if (history.length > 1) history.back(); else location.href = './?t=cup'; };
$('print').onclick = () => {
  if (window.PoolApp && PoolApp.print) PoolApp.print(document.title);
  else if (/; wv\)/.test(navigator.userAgent)) $('note').textContent = 'Printing needs the new version of the app. Or open this address in Chrome: ' + location.href.split('?')[0];
  else window.print();
};
load(); watch(slug, load, 30000);
