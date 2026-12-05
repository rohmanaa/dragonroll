const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.join(__dirname, '..');
const js = fs.readFileSync(path.join(root, 'src/views/play.js'), 'utf8');
const css = fs.readFileSync(path.join(root, 'src/styles/pages/play.css'), 'utf8');

/* tirai gelap antar-halaman: menutup dulu, ganti halaman, buka setelah siap; ada pengaman agar tidak macet gelap */
assert.match(js, /function cover\(\)[\s\S]*?tr\.classList\.add\('on'\)[\s\S]*?trTimer = setTimeout\(reveal, TR_MAX\)/, 'tirai menutup seketika dan punya pengaman TR_MAX');
assert.match(js, /function reveal\(\)[\s\S]*?tr\.classList\.remove\('on'\)/, 'reveal membuka tirai');
assert.match(js, /cover: cover, reveal: reveal/, 'tirai dipasang ke UT.Spa');
/* layar muat gameplay: satu-satunya overlay #ov; tidak ada sisa tirai awan lama */
assert.doesNotMatch(js, /\b(?:showOv|hideOv|doShow)\b|(?<![.\w])settle\b/, 'kode tirai awan lama sudah dibuang');   // UT.Spa.settle (pemakai) boleh; fungsi settle lokal lama tidak
assert.doesNotMatch(css, /ovspin|#ov\.(?:quiet|pending|hide)|#ov \.ld/, 'CSS ring/tirai lama sudah dibuang');
assert.match(css, /#ov\[hidden\]\{display:none\}/, 'ov[hidden] mengalahkan display:flex');
assert.doesNotMatch(js, /\b(?:pct|setP|creepRaf)\b/, 'loading antar-halaman tidak menampilkan persentase palsu');

console.log('ok - page transitions cover immediately, show the loading spinner only when needed, and avoid fake percentages');
