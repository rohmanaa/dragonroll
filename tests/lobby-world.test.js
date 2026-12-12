/* Lobby dunia kastil: latar 1920x1080 + objek yang bisa diketuk (data-act) + tile HUD bawah + tombol MULAI balon + sprinkle saat ditap. */
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const root = p => path.join(__dirname, '..', p);
const rd = f => fs.readFileSync(root(f), 'utf8');
const html = rd('pages/lobby.html'), css = rd('src/styles/pages/lobby-world.css'), js = rd('src/views/lobby-world.js'), lj = rd('data/lobby/js/lobby.js');

assert.ok(fs.existsSync(root('assets/images/background/lobby-dunia-kastil.webp')));
assert.ok(html.includes('id="world" src="assets/images/background/lobby-dunia-kastil.webp"') && html.includes('id="objs"'));
assert.ok(html.indexOf('lobby-world.css') > html.indexOf('lobby.css'), 'CSS dunia dimuat setelah CSS Lobby (menimpa posisi tile)');
/* objek dunia: tiap kotak punya data-act yang dikenal lobby.js */
const acts = [...html.matchAll(/class="obj[^"]*" id="o-[a-z]+" data-act="([a-z]+)"/g)].map(m => m[1]);
assert.deepStrictEqual(acts.sort(), ['chest', 'guild', 'inventory', 'mulai', 'tambang', 'toko']);
for (const a of acts) assert.ok(a === 'chest' || a === 'guild' || lj.includes(a + ':') || lj.includes("'" + a + "'"), 'aksi tak dikenal: ' + a);
assert.ok(/id="o-guild"[^>]*aria-label="Guild \(terkunci\)"/.test(html) && /class="obj locked"/.test(html));
/* semua gambar yang dirujuk Lobby ada */
[...html.matchAll(/(?:src|data-image)="(assets\/[^"]+)"/g)].forEach(m => assert.ok(fs.existsSync(root(m[1])), 'aset hilang: ' + m[1]));
/* HUD: kiri Karakter+Koleksi+Ranking, kanan Misi(penuh)+Hadiah+Mancing; grup lipat & tile objek dihapus */
for (const id of ['b-char', 'b-pet', 'b-rank', 'b-misi', 'b-hadiah', 'b-mancing']) assert.ok(html.includes('id="' + id + '"'), id);
for (const gone of ['id="b-shop"', 'id="b-guild"', 'id="b-inv"', 'id="b-chest"', 'id="grp"']) assert.ok(!html.includes(gone), gone);
assert.ok(/class="lbt ut-tile ut-tile-k" id="b-misi"/.test(html) && /class="lbt sm ut-tile ut-tile-k" id="b-hadiah"/.test(html));
assert.ok(html.includes('data-act="hadiah"') && lj.includes("if(act==='hadiah'){if(DR)DR.open();return}"), 'tile Hadiah membuka modal Hadiah Harian');
assert.ok(lj.includes("setBadge('giftDot'") && html.includes('id="giftDot"') && html.includes('id="mineDot"') && html.includes('id="chestDot"'));
/* MULAI = balon kaca berikon dadu, ujung runcing ke atas; data-act tetap 'mulai' */
assert.ok(/<button id="go" class="ut-gl ut-c-g" data-act="mulai"/.test(html) && html.includes('class="gotail"') && html.includes('class="godie"'));
assert.ok(/#go\{[^}]*top:80%/.test(css) && css.includes('#go .gotail'));
/* sprinkle: idle di objek aktif (bukan terkunci), naik saat ditap, hormati reduced-motion */
assert.ok(!/id="o-guild"[^>]*>(?:(?!<\/button>)[\s\S])*class="spk/.test(html), 'objek terkunci tanpa sprinkle');
assert.ok(/id="o-toko"[^>]*>(?:(?!<\/button>)[\s\S])*class="spk/.test(html));
assert.ok(js.includes('UT.LobbyWorld') && js.includes("env.on(host, 'click'") && js.includes('prefers-reduced-motion') && lj.includes('UT.LobbyWorld.mount(env)'));
assert.ok(css.includes('@media (prefers-reduced-motion:reduce)') && css.includes('@keyframes lwBs'));
assert.ok(html.includes('src/views/lobby-world.js') && html.indexOf('lobby-world.js') < html.indexOf('data/lobby/js/lobby.js'));
console.log('ok - Lobby dunia kastil: objek + HUD + MULAI balon + sprinkle');
