require("./_boot-compat.js");
/* Tes API karakter blocky untuk gameplay: preset, tampilan dari server, aksi (serang/bertahan/sedih/sorak), mode jalan/lari.
   Jalankan: node tests/blocky-actions.test.js   (tanpa browser: canvas dipalsukan, tidak ada render WebGL) */
const assert = require('assert'), fs = require('fs'), path = require('path'), vm = require('vm');
const PG = require("./_page");
const R = path.join(__dirname, '..') + path.sep;
const read = f => PG.readFileSync(R + f, 'utf8');
const ctx = new Proxy({}, { get: (t, k) => k in t ? t[k] : (k === 'createRadialGradient' || k === 'createLinearGradient' ? () => ({ addColorStop() {} }) : () => {}), set: (t, k, v) => { t[k] = v; return true; } });
const store = {};
global.window = global; global.self = global;
global.document = { createElement: () => ({ width: 0, height: 0, style: {}, getContext: () => ctx, addEventListener() {} }), addEventListener() {}, documentElement: { classList: { add() {} } } };
global.navigator = { userAgent: 'node', hardwareConcurrency: 8, deviceMemory: 8 };
global.localStorage = { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v); }, removeItem: k => { delete store[k]; } };
global.sessionStorage = global.localStorage; global.addEventListener = () => {}; global.location = { href: '', search: '', pathname: '/gameplay.html' };
global.UT = {};
global.THREE = require(R + 'src/vendor/three.min.js');
const THREE = global.THREE;
for (const f of ['src/stores/item-catalog.js', 'src/stores/player-data.js', 'src/renderers/blocky-character.js']) vm.runInThisContext(read(f), { filename: f });
const BC = UT.BlockyCharacter;

let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };
const make = () => { const c = BC.create(THREE); return c; };
const box = c => { c.root.updateMatrixWorld(true); return new THREE.Box3().setFromObject(c.root); };
const run = (c, sec) => { for (let i = 0; i < Math.round(sec / 0.016); i++) c.tick(0.016); };
const findShield = c => { let s = null; c.root.traverse(o => { if (o.isMesh && o.material.color && o.material.color.getHex() === 0x8a5a2b) s = o; }); return s; };

t('semua preset (2 putaran seed) dibuat, tinggi badan ~2, telapak kaki di y=0 setelah tick pertama', () => {
  assert.ok(BC.create(THREE).presetCount >= 10);
  const N = make().presetCount;
  for (let i = 0; i < N * 2; i++) {
    const c = make(); c.loadPreset(i); c.tick(0.016);
    const b = box(c); assert.ok(Math.abs(c.height() - 2) < 0.3, 'tinggi ' + i);
    assert.ok(Math.abs(b.min.y) < 0.1, 'kaki preset ' + i + ' = ' + b.min.y);
  }
});
t('preset deterministik dan beragam (gender & penampilan berbeda antar seed)', () => {
  const a = make(), b = make(); a.loadPreset(5); b.loadPreset(5);
  assert.strictEqual(JSON.stringify(a.config), JSON.stringify(b.config));
  const set = new Set(); for (let i = 0; i < make().presetCount; i++) { const c = make(); c.loadPreset(i); set.add(JSON.stringify(c.config)); }
  assert.strictEqual(set.size, make().presetCount);
  const g = new Set(); for (let i = 0; i < make().presetCount; i++) { const c = make(); c.loadPreset(i); g.add(c.config.gender); } assert.strictEqual(g.size, 2);
});
t('loadFromData(look, equipped, gearDye) = loadFromPlayer untuk data yang sama; data kosong/aneh tidak error', () => {
  const PD = window.PlayerData;
  assert.strictEqual(PD.setLook({ gender: 'f', skin: 's4', eyes: { id: 'lash', dye: 'blue' }, hair: { id: 'twin', dye: 'red' }, body: { height: 1, build: 1 } }).ok, true);
  const ap = PD.appearance(), a = make(), b = make();
  a.loadFromPlayer(); b.loadFromData(ap.look, ap.equipped, ap.gearDye);
  assert.strictEqual(JSON.stringify(a.config), JSON.stringify(b.config));
  assert.strictEqual(b.config.hair.id, 'twin');
  const c = make(); c.loadFromData(null, null, null); c.tick(0.016);
  const d = make(); d.loadFromData(ap.look, { 'g.top': 'gear.top.tidak-ada', 'x': 'y' }, {}); d.tick(0.016);
  assert.ok(c.config.gender && d.config.gender);
});
t('aksi attack/block/sad/cheer selesai sendiri; perisai hanya tampak saat block; aksi tak dikenal diabaikan', () => {
  const c = make(); c.loadFromPlayer(); c.tick(0.016); const sh = findShield(c); assert.ok(sh, 'perisai ada');
  assert.strictEqual(sh.parent.visible, false);
  for (const type of ['attack', 'block', 'sad', 'cheer']) {
    c.act(type); assert.strictEqual(c.acting, type);
    run(c, 0.2); assert.strictEqual(sh.parent.visible, type === 'block', type);
    run(c, 3); assert.strictEqual(c.acting, null, type); assert.strictEqual(sh.parent.visible, false, type);
  }
  c.act('tidak-ada'); assert.strictEqual(c.acting, null);
  c.act('block', 0.3); run(c, 0.5); assert.strictEqual(c.acting, null);
});
t('pose block: perisai di depan dada (bukan di wajah/punggung); pose tidak merusak tinggi/telapak kaki', () => {
  const c = make(); c.loadFromPlayer(); c.tick(0.016); const sh = findShield(c);
  c.act('block'); run(c, 0.3); c.root.updateMatrixWorld(true);
  const p = new THREE.Vector3().setFromMatrixPosition(sh.matrixWorld);
  assert.ok(p.z > 0.3 && p.y > 0.7 && p.y < 1.4, 'perisai ' + p.toArray());
  for (const type of ['attack', 'sad', 'cheer']) { c.act(type); run(c, 0.3); const b = box(c); assert.ok(b.min.y > -0.3 && b.max.y < 2.4, type + ' ' + b.min.y + '/' + b.max.y); run(c, 3); }
});
t('mode jalan/lari/idle: tick stabil dan kembali ke idle; lompat selesai', () => {
  const c = make(); c.loadFromPlayer(); c.tick(0.016);
  for (const m of ['walk', 'run', 'idle', 'pose1', 'pose2', 'pose3']) { c.setMode(m); run(c, 0.6); const b = box(c); assert.ok(isFinite(b.min.y) && b.max.y - b.min.y < 2.6, m); }
  c.setMode('idle'); c.jump(); assert.strictEqual(c.airborne, true); run(c, 1); assert.strictEqual(c.airborne, false);
});
t('gameplay.html memuat skrip karakter baru berurutan & memakai API yang ada di rig', () => {
  const g = read('pages/gameplay.html'), main = read('src/gameplay/js/main.js');
  const idx = s => { const i = g.indexOf(s); assert.ok(i > 0, s); return i; };
  assert.ok(idx('vendor/three.r170.module.min.js') < idx('src/renderers/blocky-character.js'));
  assert.ok(idx('player-data.js') < idx('src/renderers/blocky-character.js'));
  assert.ok(idx('src/renderers/blocky-character.js') < idx('src/renderers/character-face.js'));
  assert.ok(idx('src/gameplay/js/main.js') > idx('src/renderers/blocky-character.js'));
  const used = ['loadFromPlayer', 'loadPreset', 'loadFromData', 'setMode', 'act', 'jump', 'tick', 'height'];
  const c = make(); used.forEach(k => assert.strictEqual(typeof c[k], 'function', k));
  assert.ok(/UT\.AppearanceService/.test(main) && /roomAppearance/.test(main));
});

const findHead = c => { let h = null; c.root.traverse(o => { const g = o.geometry && o.geometry.parameters; if (o.isMesh && Array.isArray(o.material) && g && g.width === 0.5 && g.height === 0.5 && g.depth === 0.5) h = o; }); return h; };
t('mata berkedip sendiri: wajah ditukar ke mata terpejam sesaat (<0,2 dtk) lalu kembali, minimal 3x dalam 30 dtk', () => {
  const c = make(); c.loadPreset(1); c.tick(0.016);
  const h = findHead(c); assert.ok(h, 'kepala ditemukan'); const open = h.material[4];
  let closedNow = false, since = 0, blinks = 0, maxClosed = 0;
  for (let i = 0; i < Math.round(30 / 0.016); i++) {
    c.tick(0.016);
    const isClosed = h.material[4] !== open;
    if (isClosed) { since += 0.016; maxClosed = Math.max(maxClosed, since); if (!closedNow) blinks++; } else since = 0;
    closedNow = isClosed;
  }
  assert.ok(blinks >= 3, 'kedip ' + blinks + 'x'); assert.ok(maxClosed < 0.2, 'terpejam ' + maxClosed + ' dtk');
  let reopened = false; for (let k = 0; k < 20 && !reopened; k++) { c.tick(0.016); reopened = h.material[4] === open; } /* kedip paling lama 0,11 dtk: pasti terlihat terbuka lagi dalam 0,3 dtk */
  assert.ok(reopened, 'mata kembali terbuka');
});
t('mata gaya "Tertutup" tidak berkedip; ganti penampilan membangun ulang kepala tanpa error', () => {
  const c = make(); c.loadPreset(1); c.apply({ eyes: { id: 'closed', dye: 'blue' } }); c.tick(0.016);
  const h = findHead(c), m0 = h.material[4]; run(c, 12); assert.strictEqual(h.material[4], m0);
  c.apply({ eyes: { id: 'round', dye: 'blue' } }); run(c, 1); assert.ok(findHead(c));
});
t('aksi baru wave/flip/backflip/spin/roll: selesai sendiri, badan kembali tegak di tempat, tidak menembus lantai', () => {
  for (const type of ['wave', 'flip', 'backflip', 'spin', 'roll']) {
    const c = make(); c.loadPreset(2); c.tick(0.016); assert.strictEqual(c.acting, null);
    c.act(type); assert.strictEqual(c.acting, type, type);
    let maxRx = 0, maxRy = 0, minY = 0;
    for (let i = 0; i < Math.round((type === "wave" ? 2.3 : 1.4) / 0.016); i++) {
      c.tick(0.016); maxRx = Math.max(maxRx, Math.abs(c.root.rotation.x)); maxRy = Math.max(maxRy, Math.abs(c.root.rotation.y));
      if (type === 'roll' || type === 'flip' || type === 'backflip') minY = Math.min(minY, box(c).min.y);
    }
    assert.strictEqual(c.acting, null, type); assert.strictEqual(c.airborne, false, type);
    assert.strictEqual(c.root.rotation.x, 0, type); assert.strictEqual(c.root.rotation.y, 0, type);
    assert.ok(Math.abs(c.root.position.z) < 1e-9, type); assert.ok(Math.abs(c.root.position.y) < 1e-6, type);
    if (type === 'flip' || type === 'backflip' || type === 'roll') assert.ok(maxRx > 5.5, type + ' putaran ' + maxRx);
    if (type === 'spin') assert.ok(maxRy > 5.5, 'spin ' + maxRy);
    assert.ok(minY > -0.2, type + ' menembus lantai ' + minY);
    assert.ok(Math.abs(box(c).min.y) < 0.15, type + ' kaki kembali ke lantai');
  }
});
t('aksi dadu spinball/toss/dribble/throw dan bow tetap tersedia pada API gameplay', () => {
  const c = make();
  assert.ok(c.bow && c.arrow);
  assert.strictEqual(c.bowReleaseAt(1), 0.74);
  assert.strictEqual(typeof c.setBowAim, 'function');
  for (const type of ['spinball', 'toss', 'dribble', 'throw', 'bow']) {
    c.act(type);
    assert.strictEqual(c.acting, type, type);
    run(c, 4);
    assert.strictEqual(c.acting, null, type);
  }
});
t('arah salto: flip ke depan (rotasi x +), backflip ke belakang (rotasi x -); salto saat sedang di udara diabaikan', () => {
  const a = make(), b = make(); a.tick(0.016); b.tick(0.016);
  a.act('flip'); b.act('backflip'); run(a, 0.3); run(b, 0.3);
  assert.ok(a.root.rotation.x > 0.5 && b.root.rotation.x < -0.5, a.root.rotation.x + ' / ' + b.root.rotation.x);
  const c = make(); c.tick(0.016); c.jump(); c.tick(0.016); c.act('flip'); assert.strictEqual(c.acting, null);
});
t('lari lalu loncat lalu berguling (urutan lobby) stabil: tinggi badan ~2 dan tidak ada NaN', () => {
  const c = make(); c.loadPreset(3); c.tick(0.016);
  c.setMode('run'); run(c, 1.2); c.jump(); run(c, 0.9); c.act('roll'); run(c, 1.0); c.act('attack'); run(c, 0.4); c.setMode('idle'); run(c, 1.5);
  const b = box(c); assert.ok(isFinite(b.min.y) && isFinite(b.max.y)); assert.ok(Math.abs(c.height() - 2) < 0.3);
  assert.ok(Math.abs(b.min.y) < 0.15, 'kaki di lantai ' + b.min.y);
});

t('lobby.html: semua aksi yang dijadwalkan dikenal rig, dan jadwal dipanggil di loop', () => {
  const l = read('data/lobby/js/lobby.js'), names = new Set(); let m; const re = /bc\.act\('([a-z]+)'\)/g;
  while ((m = re.exec(l))) names.add(m[1]);
  assert.ok(names.size >= 6, 'aksi lobby: ' + [...names]);
  for (const nm of names) { const c = make(); c.tick(0.016); c.act(nm); assert.strictEqual(c.acting, nm, 'aksi lobby tidak dikenal: ' + nm); }
  assert.ok(/bc\.tick\(motionDt\);stepLobby\(motionDt\)/.test(l), 'stepLobby dipanggil tiap frame');
  assert.ok(/startLobbyAct\(\);buzz\(\)/.test(l), 'tap karakter memicu aksi');
});

const meshCount = c => { let k = 0; c.root.traverse(o => { if (o.isMesh) k++; }); return k; };
const groupsOf = c => { const out = new Set(); c.root.traverse(o => { if (o.isGroup) out.add(o); }); return out; };
t('beliung (setTool) menempel di tangan kanan, ikut pergelangan, bisa dilepas, dan bertahan saat penampilan diganti', () => {
  const c = make(); c.loadPreset(1); c.tick(0.016); const base = meshCount(c), g0 = groupsOf(c);
  c.setTool('pickaxe'); assert.strictEqual(meshCount(c) - base, 7, 'beliung = 7 balok');
  const tg = [...groupsOf(c)].find(g => !g0.has(g)); assert.ok(tg && tg.children.length === 7, 'grup beliung baru ada'); const r0 = tg.rotation.x;
  c.act('mine'); run(c, 0.2); assert.notStrictEqual(tg.rotation.x, r0, 'beliung ikut pergelangan saat menambang');
  c.apply({ hair: { id: 'short', dye: 'brown' } }); c.tick(0.016); assert.ok(tg.parent, 'beliung tetap terpasang setelah ganti penampilan');
  c.setTool(null); assert.strictEqual(tg.parent, null, 'terlepas'); assert.strictEqual(meshCount(c) <= base + 3, true);
  const gone = meshCount(c); c.setTool('apapun'); assert.strictEqual(meshCount(c), gone, 'alat tak dikenal diabaikan');
});
t('aksi mine: berulang tanpa pose netral, tiap siklus 1 hantaman, tangan kanan terangkat saat angkat dan turun saat hantam', () => {
  const c = make(); c.loadPreset(2); c.tick(0.016); c.setTool('pickaxe');
  assert.strictEqual(c.strikes, 0); let hits = 0, last = 0, upMin = 0, downMax = -9;
  for (let k = 0; k < Math.round(5 / 0.016); k++) { if (!c.acting) c.act('mine'); c.tick(0.016); if (c.strikes !== last) { hits += c.strikes - last; last = c.strikes; } }
  assert.ok(hits >= 5 && hits <= 7, 'hantaman dalam 5 dtk: ' + hits + ' (~1,2x per dtk)');
  c.setMode('idle'); run(c, 1.2); assert.strictEqual(c.acting, null, 'aksi selesai bila tidak diulang');
  const box2 = new THREE.Box3().setFromObject(c.root); assert.ok(Math.abs(box2.min.y) < 0.15, 'kaki tetap di lantai');
});
console.log(n + ' tes lulus');




