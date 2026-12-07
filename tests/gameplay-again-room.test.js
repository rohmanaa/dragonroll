const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const js = fs.readFileSync(path.join(__dirname, '..', 'src/gameplay/js/main.js'), 'utf8');
const i = js.indexOf("$('btnAgain').addEventListener('click'");
assert.ok(i > 0, 'handler Main lagi ada');
const h = js.slice(i, i + 700);
/* lokal dari room -> kembali ke ROOM dulu (bukan langsung gameplay); hati dipotong saat Mulai di room */
assert.match(h, /!ONLINE_ROOM&&lr&&lr\.type==='room'\)\{ exitToRoom\(\); return; \}/, 'Main lagi (lokal, dari room) -> exitToRoom()');
assert.ok(h.indexOf('exitToRoom()') < h.indexOf('againGate()'), 'jalur room tidak memotong hati dua kali (againGate hanya untuk jalur ulang-di-tempat)');
/* online & tanpa data room tetap ulang di tempat */
assert.match(h, /againGate\(\)\.then\(ok=>\{ if\(ok\) startGame\(mode,lastSkins\)/, 'cadangan: ulang di tempat');
console.log('ok - Main lagi: permainan lokal kembali ke room dulu; online/tanpa room tetap ulang di tempat');
