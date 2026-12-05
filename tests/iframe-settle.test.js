require("./_boot-compat.js");
/* Halaman iframe (Tambang, Power-up): tirai dibuka setelah render JS selesai (DOM tenang) + gambar/CSS url()/font siap, bukan sekadar event load. */
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const js = fs.readFileSync(path.join(__dirname, '..', 'src/views/play.js'), 'utf8');
const i = js.indexOf("f.addEventListener('load'"), body = js.slice(i, i + 6000);
assert.ok(/new w\.MutationObserver/.test(body) && /n - last >= 90 \|\| n - t0 >= 700/.test(body), 'menunggu DOM tenang (maks 700 ms)');
assert.ok(/UT\.Spa\.settle\(wd\.body \|\| wd\.documentElement\)/.test(body), 'gambar <img> + url() CSS lewat UT.Spa.settle');
assert.ok(/ff\.ready/.test(body) && /IFR_MAX = 2000/.test(body) && /Promise\.race\(\[fonts/.test(body), 'font siap, dengan batas total 2 dtk');
assert.ok(/\.then\(reveal, reveal\)/.test(body), 'tirai selalu dibuka (juga bila galat)');
console.log('ok - tirai halaman iframe menunggu render + gambar + font (maks 2 dtk)\n1 tes lulus');
