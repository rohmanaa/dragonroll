const assert = require('assert');
const fs = require('fs');
const PG = require("./_page");
const path = require('path');
const root = path.join(__dirname, '..');
const rawLobby = fs.readFileSync(path.join(root, 'pages/lobby.html'), 'utf8');
const lobby = PG.readFileSync(path.join(root, 'pages/lobby.html'), 'utf8');

assert.ok(rawLobby.includes('src/styles/pages/lobby.css'));
assert.ok(lobby.includes('src/styles/scene-bg.css'));
assert.ok(lobby.includes('src/renderers/scene-bg.js" data-auto data-preset="soft" data-image="assets/images/background/lobby-ular-tangga.webp"'));
assert.ok(lobby.includes('.sbg-clouds{display:none!important}'));
assert.ok(lobby.includes('.sbg-stars,.sbg-moon,.sbg-fog,.sbg-rays{display:none!important}'));
assert.ok(lobby.includes('.sbg-lights{opacity:.3}'));
assert.ok(lobby.includes('html[data-ambience="night"] .sbg-img{filter:brightness(.72) saturate(.9) hue-rotate(5deg)!important}'));
assert.ok(lobby.includes('#gl3d{position:fixed;inset:0;width:100%;height:100%;display:block;z-index:1;pointer-events:none}'));
assert.ok(lobby.includes('#wrap{z-index:2}'));
assert.ok(lobby.includes('.sbg{z-index:0!important}'));
assert.ok(lobby.includes('floor.position.set(0,-2.62,0)'));
assert.ok(lobby.includes('hero.position.set(0,-2.60,0)'));
assert.ok(lobby.includes('UT.FloatingIsland.contactShadow(THREE,3.6,2.2,.9)'));
assert.ok(lobby.includes('contact.position.set(0,-2.62,.12)'));
assert.ok(lobby.includes('const LOBBY_MOTION_SCALE=.72;'));
assert.ok(lobby.includes('bc.tick(motionDt);stepLobby(motionDt);'));
assert.ok(lobby.includes('id="gl3d"'));
assert.ok(lobby.includes('src/fx/floating-island.js'));
assert.ok(lobby.includes('UT.FloatingIsland.contactShadow(THREE'));
assert.ok(!lobby.includes('UT.FloatingIsland.create(THREE'));
assert.ok(!lobby.includes('id="bdrop"'));
assert.ok(lobby.includes('assets/images/background/lobby-ular-tangga.webp'));
assert.ok(!lobby.includes('lobby-kastel.webp') && !lobby.includes('data-lights="lobby"'), 'latar kastel lama & lampu khusus kastel sudah dilepas');
assert.ok(!lobby.includes('lobby-bg.webp'));
/* Emerald & Coin = komponen bersama resource-bar (ikon dipecahkan oleh komponen, bukan ditulis di lobby.html) */
assert.ok(lobby.includes('data-rbar="gem"') && lobby.includes('data-rbar="coin"'));
assert.ok(lobby.includes('src/components/resource-bar/resource-bar.js'));
assert.ok(PG.readFileSync(path.join(root, 'src/components/resource-bar/resource-bar.js'), 'utf8').includes("'ikon-koin-emas.webp'"));
assert.ok(!lobby.includes('assets/images/icon/mode/console.webp'));
assert.ok(lobby.includes('AUR.only(bc.root,UT.AuraView.equippedKey(),{facing:-hero.rotation.y})'));
assert.ok(lobby.includes('AUR.update(motionDt)'));
assert.ok(lobby.includes('bc.tick(motionDt)'));
assert.ok(lobby.includes('const lobbyActs='));
assert.ok(!lobby.includes("$('#md').classList"));

const background = PG.readFileSync(path.join(root, 'assets/images/background/lobby-ular-tangga.webp'));
assert.strictEqual(background.toString('ascii', 0, 4), 'RIFF');
assert.strictEqual(background.toString('ascii', 8, 12), 'WEBP');
for (const icon of ['assets/images/ui/hud/ikon-koin-emas.webp']) {
  const image = PG.readFileSync(path.join(root, icon));
  assert.strictEqual(image.toString('ascii', 0, 4), 'RIFF');
  assert.strictEqual(image.toString('ascii', 8, 12), 'WEBP');
}
assert.ok(lobby.includes('assets/images/ui/item-icons/podium.webp'));
assert.ok(lobby.includes('assets/images/buttons/tombol-play-lobby.webp'));
console.log('ok - lobby keeps ui-newgui HUD over main WebP backdrop, character, aura, and animations');


