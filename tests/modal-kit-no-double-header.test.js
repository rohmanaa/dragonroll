require("./_boot-compat.js");
/* Dialog yang sudah memakai skin bersama (.ut-mk) tidak boleh dapat judul/panel kedua dari CSS lama halamannya (header ganda). Kasus: modal konfirmasi Tambang. */
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const rd = f => fs.readFileSync(path.join(__dirname, '..', f), 'utf8');
const html = rd('pages/tambang.html');
assert.ok(/class="tambang-panel ut-mk"/.test(html) && /id="tambang-mt" class="ut-mk-t"/.test(html), 'modal Tambang memakai skin kit');
for (const f of ['src/tambang/css/tambang-coc.css', 'src/tambang/css/tambang-hud.css']) {
  const css = rd(f).replace(/\/\*[\s\S]*?\*\//g, '');
  assert.ok(!/\.tambang-panel\s*>\s*h3\s*\{/.test(css), f + ': tidak ada gaya judul pil lama (.tambang-panel>h3)');
  assert.ok(!/\.tambang-panel::before\s*\{/.test(css), f + ': tidak ada panel gradasi lama (.tambang-panel::before)');
}
console.log('ok - modal Tambang: hanya header kit (tanpa pil ungu/panel lama)\n1 tes lulus');
