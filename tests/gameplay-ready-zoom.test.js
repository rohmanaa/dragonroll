const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const js = fs.readFileSync(path.join(__dirname, '..', 'src/gameplay/js/ready.js'), 'utf8');

/* Alur: semua kartu terpilih -> SEMUA kartu dibuka (flip) -> baru kartu tiap pemain manusia zoom sinematik SERENTAK dari posisinya sendiri. */
assert.match(js, /function popCard\(s, p, i, h\)/, 'popCard menerima indeks & jumlah kartu yang zoom serentak');
assert.match(js, /tx = vw \* \(i \+ 1\) \/ \(h \+ 1\)/, 'tiap kartu terbang ke slot kiri-kanan miliknya sendiri (tidak menumpuk)');
assert.match(js, /mine\.forEach\(function \(s, i\) \{ dur = Math\.max\(dur, popCard\(s, s\.owner, i, mine\.length\)\)/, 'semua kartu manusia di-zoom dalam satu putaran (serentak)');
assert.doesNotMatch(js, /zoomNext|queue\.shift/, 'tidak ada zoom berurutan satu per satu');
const all = js.slice(js.indexOf('function allPicked()'), js.indexOf('doc.body.appendChild(root)'));
const iFlip = all.indexOf("classList.add('revealed')"), iZoom = all.indexOf('popCard(s, s.owner');
assert.ok(iFlip > -1 && iZoom > -1, 'allPicked membuka kartu dan meng-zoom kartu');
assert.match(all, /A\(\)\.start\(reg\('pick-zoom0'\), flipEnd \+ 450, zoom\)/, 'zoom baru jalan setelah semua kartu selesai di-flip');
assert.match(all, /A\(\)\.start\(reg\('pick-flip'\), 600, reveal\)/, 'setelah semua terpilih: buka semua kartu dulu');
/* zoom sinematik */
for (const cls of ['rk-spot', 'rk-rays', 'rk-shine', 'rk-spark', 'rk-focus']) assert.ok(js.includes(cls), 'efek sinematik ' + cls + ' ada');
assert.match(js, /perspective\(1000px\)/, 'kartu miring 3D saat zoom');
console.log('ok - ready.js: semua kartu dibuka dulu, baru zoom sinematik serentak (POV masing-masing)');
