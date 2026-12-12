/* Komponen collapse-button & tile-button (assets/components) dan pemakaiannya di Lobby. */
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const rd = f => fs.readFileSync(path.join(__dirname, '..', f), 'utf8');
const html = rd('pages/lobby.html'), css = rd('src/styles/pages/lobby.css');
const col = rd('src/components/collapse-button/collapse-button.css'), tile = rd('src/components/tile-button/tile-button.css');
assert(html.includes('src/components/tile-button/tile-button.css') && html.includes('src/components/collapse-button/collapse-button.css'));
assert(html.indexOf('collapse-button.css') < html.indexOf('src/styles/pages/lobby.css'), 'komponen dimuat sebelum CSS halaman');
/* Lobby dunia kastil: grup lipat (Tambang/Mancing/Ranking) dihapus; Guild/Toko/Inventory/Tambang/Chest = objek dunia (#objs), sisanya tile HUD */
assert(!/id="grp"/.test(html) && !/id="grpt"/.test(html), 'grup lipat sudah tidak ada di Lobby');
assert(/id="b-char"/.test(html) && /ut-tile ut-tile-y" id="b-char"/.test(html));
for (const id of ['b-pet', 'b-misi', 'b-rank', 'b-hadiah', 'b-mancing']) assert(new RegExp('ut-tile ut-tile-k" id="' + id + '"').test(html), id);
for (const id of ['o-guild', 'o-mulai'.replace('mulai', 'main'), 'o-inventory', 'o-tambang', 'o-toko', 'o-chest']) assert(html.includes('id="' + id + '" data-act="'), id);
assert(!/tile-stage-(aktif|terkunci)/.test(css), 'gambar tile lama tidak dipakai Lobby');
assert(col.includes(':is(.collapsed, .shut)') && tile.includes('.ut-tile-y') && tile.includes('.ut-tile-k') && tile.includes('.ut-tile-d'));
console.log('ok - Lobby memakai komponen collapse-button dan tile-button');

