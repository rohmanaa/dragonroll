const assert = require('assert');
const fs = require('fs');
const PG = require("./_page");
const path = require('path');
const root = path.join(__dirname, '..');
const rawLobby = fs.readFileSync(path.join(root, 'pages/lobby.html'), 'utf8');
const lobby = PG.readFileSync(path.join(root, 'pages/lobby.html'), 'utf8');

assert.ok(rawLobby.includes('src/styles/pages/lobby.css'));
assert.ok(lobby.includes('src/styles/scene-bg.css'));
assert.ok(lobby.includes('src/renderers/scene-bg.js" data-auto data-preset="soft" data-image="assets/images/background/lobby-dunia-kastil.webp"'));
assert.ok(lobby.includes('.sbg-clouds{display:none!important}'));
assert.ok(lobby.includes('.sbg-stars,.sbg-moon,.sbg-fog,.sbg-rays{display:none!important}'));
assert.ok(lobby.includes('.sbg-lights{opacity:.3}'));
assert.ok(lobby.includes('html[data-ambience="night"] .sbg-img{filter:brightness(.72) saturate(.9) hue-rotate(5deg)!important}'));
assert.ok(lobby.includes('#wrap{z-index:2}'));
assert.ok(lobby.includes('.sbg{z-index:0!important}'));
assert.ok(!lobby.includes('id="bdrop"'));
assert.ok(lobby.includes('assets/images/background/lobby-dunia-kastil.webp'));
assert.ok(!lobby.includes('lobby-kastel.webp') && !lobby.includes('data-lights="lobby"'), 'latar kastel lama & lampu khusus kastel sudah dilepas');
assert.ok(!lobby.includes('lobby-bg.webp'));
/* karakter 3D lobi dihapus: tanpa kanvas #gl3d, three.js, aura, animasi, ketuk-karakter */
for (const gone of ['id="gl3d"', 'three.min.js', 'blocky-character.js', 'aura-view.js', 'floating-island.js', 'buildHero', 'stepLobby', 'LOBBY_MOTION_SCALE', 'AUR.update']) assert.ok(!lobby.includes(gone), 'sudah dihapus dari lobi: ' + gone);
assert.ok(lobby.includes('Karakter 3D di lobby DIHAPUS'));
/* Emerald & Coin = komponen bersama resource-bar (ikon dipecahkan oleh komponen, bukan ditulis di lobby.html) */
assert.ok(lobby.includes('data-rbar="gem"') && lobby.includes('data-rbar="coin"'));
assert.ok(lobby.includes('src/components/resource-bar/resource-bar.js'));
assert.ok(PG.readFileSync(path.join(root, 'src/components/resource-bar/resource-bar.js'), 'utf8').includes("'ikon-koin-emas.webp'"));
assert.ok(!lobby.includes('assets/images/icon/mode/console.webp'));
assert.ok(!lobby.includes("$('#md').classList"));

const background = PG.readFileSync(path.join(root, 'assets/images/background/lobby-dunia-kastil.webp'));
assert.strictEqual(background.toString('ascii', 0, 4), 'RIFF');
assert.strictEqual(background.toString('ascii', 8, 12), 'WEBP');
for (const icon of ['assets/images/ui/hud/ikon-koin-emas.webp']) {
  const image = PG.readFileSync(path.join(root, icon));
  assert.strictEqual(image.toString('ascii', 0, 4), 'RIFF');
  assert.strictEqual(image.toString('ascii', 8, 12), 'WEBP');
}
assert.ok(lobby.includes('assets/images/ui/item-icons/podium.webp'));
assert.ok(lobby.includes('assets/images/ui/feature-icons/dadu.webp'), 'tombol MULAI memakai ikon dadu'); /* dulu tombol-play-lobby.webp */
console.log('ok - lobby keeps ui-newgui HUD over main WebP backdrop, character, aura, and animations');


