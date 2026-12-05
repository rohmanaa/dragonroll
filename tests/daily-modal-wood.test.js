const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const css = fs.readFileSync(path.join(root, 'src/styles/pages/daily-modal.css'), 'utf8');
/* modal Hadiah Harian: HANYA tekstur diganti kayu (panel, bingkai kartu, isi kartu); tata letak/ukuran tidak disentuh */
const kit = fs.readFileSync(path.join(root, 'src/components/modal/modal-kit.css'), 'utf8');
assert.match(kit, /\.ut-mk \{[^}]*background: url\(\.\.\/\.\.\/\.\.\/assets\/images\/ui\/panel-dialog\/kartu-kayu-tekstur\.webp\)/, 'semua modal .ut-mk (chest, hadiah harian, dll) memakai tekstur kayu');
assert.doesNotMatch(kit, /repeating-linear-gradient\(90deg, rgba\(0, 0, 0, \.06\)/, 'gradien cokelat polos lama sudah diganti');
const hud = fs.readFileSync(path.join(root, 'src/gameplay/css/hud-mockup.css'), 'utf8');
assert.match(hud, /#exitConfirm \.lm-box\.ut-mk \{[^}]*kartu-kayu-tekstur\.webp[^}]*!important/, 'konfirmasi keluar gameplay juga kayu');
assert.match(css, /#dailyMd \.dc\.ut-sc\{background:[^}]*kartu-kayu-tekstur\.webp/, 'bingkai kartu hari = kayu');
assert.match(css, /#dailyMd \.dc \.ut-sc-ico\{background:url\([^)]*kartu-kayu-gelap\.webp/, 'isi kartu hari = kayu gelap');
for (const f of ['kartu-kayu-tekstur', 'kartu-kayu-gelap']) assert.ok(fs.existsSync(path.join(root, 'assets/images/ui/panel-dialog', f + '.webp')), f + ' ada');
assert.match(css, /#dbox\{width:1240px;padding:104px 56px 40px/, 'ukuran/padding modal tidak berubah');
console.log('ok - modal kit + hadiah harian + chest: tekstur kayu, ukuran & gaya tetap');
