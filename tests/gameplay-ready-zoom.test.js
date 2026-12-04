const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const js = fs.readFileSync(path.join(__dirname, '..', 'src/gameplay/js/ready.js'), 'utf8');

/* Setelah semua memilih: kartu tiap pemain manusia zoom SERENTAK dari posisinya sendiri; kartu lain tidak dibalik. */
assert.match(js, /function popCard\(s, p, i, h\)/, 'popCard menerima indeks & jumlah kartu yang zoom serentak');
assert.match(js, /tx = vw \* \(i \+ 1\) \/ \(h \+ 1\)/, 'tiap kartu terbang ke slot kiri-kanan miliknya sendiri (tidak menumpuk)');
assert.match(js, /mine\.forEach\(function \(s, i\) \{[^}]*popCard\(s, s\.owner, i, mine\.length\)/, 'semua kartu manusia di-zoom dalam satu putaran (serentak)');
assert.doesNotMatch(js, /zoomNext|queue\.shift/, 'tidak ada lagi zoom berurutan satu per satu');
assert.match(js, /if \(!dur\) \{ reveal\(\); return; \}/, 'flip semua kartu hanya sebagai cadangan bila WAAPI tidak ada');
/* jalur utama tidak membalik kartu */
const all = js.slice(js.indexOf('function allPicked()'), js.indexOf('doc.body.appendChild(root)'));
const main = all.slice(all.indexOf('var mine ='));
assert.doesNotMatch(main, /classList\.add\('revealed'\)/, 'jalur zoom tidak menandai kartu revealed');
console.log('ok - ready.js: kartu terpilih zoom serentak (POV masing-masing), tanpa membuka semua kartu');
