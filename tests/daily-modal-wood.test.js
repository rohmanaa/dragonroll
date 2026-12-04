const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const css = fs.readFileSync(path.join(__dirname, '..', 'src/styles/pages/daily-modal.css'), 'utf8');
const root = path.join(__dirname, '..');
/* modal Hadiah Harian: HANYA tekstur diganti kayu (panel, bingkai kartu, isi kartu); tata letak/ukuran tidak disentuh */
assert.match(css, /#dbox\.ut-mk\{background:url\(\.\.\/\.\.\/\.\.\/assets\/images\/ui\/panel-dialog\/kartu-kayu-tekstur\.webp\)/, 'panel memakai tekstur kayu');
assert.match(css, /#dailyMd \.dc\.ut-sc\{background:[^}]*kartu-kayu-tekstur\.webp/, 'bingkai kartu hari = kayu');
assert.match(css, /#dailyMd \.dc \.ut-sc-ico\{background:url\([^)]*kartu-kayu-gelap\.webp/, 'isi kartu hari = kayu gelap');
for (const f of ['kartu-kayu-tekstur', 'kartu-kayu-gelap']) assert.ok(fs.existsSync(path.join(root, 'assets/images/ui/panel-dialog', f + '.webp')), f + ' ada');
assert.match(css, /#dbox\{width:1240px;padding:104px 56px 40px/, 'ukuran/padding modal tidak berubah');
console.log('ok - daily modal: tekstur kayu, ukuran & gaya tetap');
