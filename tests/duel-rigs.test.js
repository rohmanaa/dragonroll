require("./_boot-compat.js");
/* Rig karakter duel (UT.DuelRigs): Shuri & Raja Blok. Tanpa WebGL: mesh dibangun dengan THREE node + canvas stub. */
const assert = require('assert'), fs = require('fs'), path = require('path'), vm = require('vm');
const ROOT = path.join(__dirname, '..'), rd = f => fs.readFileSync(path.join(ROOT, f), 'utf8');
const THREE = require(path.join(ROOT, 'src/vendor/three.min.js'));
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok - ' + name); };
const canvas = () => ({ width: 0, height: 0, getContext: () => ({ fillStyle: '', fillRect() {}, drawImage() {}, clearRect() {} }) });
function boot(pre, withDom = true) {
  const w = { UT: {} }; w.window = w; if (pre) pre(w);
  const ctx = vm.createContext(Object.assign(w, { console, Math, JSON, Object, Array }, withDom ? { document: { createElement: canvas } } : {}));
  vm.runInContext(rd('src/renderers/duel-rigs.js'), ctx, { filename: 'duel-rigs.js' });
  return w;
}
const meshes = o => { let c = 0; o.traverse(x => { if (x.isMesh) c++; }); return c; };

t('keys, resolve: shuri & rajablok dikenal; kunci lain ditolak', () => {
  const R = boot().UT.DuelRigs;
  assert.deepStrictEqual(Array.from(R.keys), ['shuri', 'rajablok']);
  assert.deepStrictEqual([R.resolve('shuri').ok, R.resolve('rajablok').ok], [true, true]);
  assert.strictEqual(R.resolve('shuri').type, 'duel-rig');
  const bad = R.resolve('steve'); assert.strictEqual(bad.ok, false); assert.strictEqual(bad.reason, 'unknown-model');
});
t('create: root berisi puluhan mesh, kontrak mirip rig adapter (root, parts, dispose, fallback null)', () => {
  const R = boot().UT.DuelRigs;
  ['shuri', 'rajablok'].forEach(k => {
    const r = R.create(THREE, k);
    assert.strictEqual(r.ok, true, k); assert.strictEqual(r.baseModelKey, k); assert.strictEqual(r.fallback, null);
    assert.ok(r.root.isGroup && meshes(r.root) >= 40, k + ' mesh=' + meshes(r.root));
    assert.strictEqual(typeof r.dispose, 'function'); assert.strictEqual(r.capabilities.procedural, true);
    r.dispose(); r.dispose();   /* idempoten */
  });
});
t('setPose menggerakkan sendi (kepala, bahu) lewat applyPose', () => {
  const r = boot().UT.DuelRigs.create(THREE, 'rajablok');
  r.setPose({ hy: .5, srx: -1.2 });
  assert.ok(Math.abs(r.rig.head.rotation.y - .5) < 1e-9); assert.ok(Math.abs(r.rig.shR.rotation.x + 1.2) < 1e-9);
});
t('toolkit: pembangun & sistem pose lengkap (±30 sendi)', () => {
  const T = boot().UT.DuelRigs.toolkit(THREE);
  ['buildArcher', 'buildKnight', 'applyPose', 'Z', 'mat', 'bx', 'gp', 'faceTex', 'knightFace'].forEach(k => assert.strictEqual(typeof T[k], 'function', k));
  assert.ok(Object.keys(T.Z()).length >= 29);
});
t('tanpa THREE atau DOM: gagal rapi, tidak melempar', () => {
  const R = boot(null, false).UT.DuelRigs;
  assert.strictEqual(R.create(null, 'shuri').reason, 'three-unavailable');
  assert.strictEqual(R.create(THREE, 'shuri').reason, 'dom-unavailable');
  assert.strictEqual(R.create(THREE, 'nama-asing').reason, 'unknown-model');
});
t('terdaftar di UT.CharacterRigAdapter (rig palet tetap dilayani adapter asli)', () => {
  const w = boot(w0 => { w0.UT.CharacterRigAdapter = { resolve: k => ({ ok: k === 'steve', k }), create: (T, k) => ({ ok: k === 'steve', via: 'asli' }) }; });
  const ad = w.UT.CharacterRigAdapter;
  assert.strictEqual(ad.__duelRigs, true);
  assert.strictEqual(ad.resolve('shuri').ok, true); assert.strictEqual(ad.resolve('rajablok').type, 'duel-rig');
  assert.strictEqual(ad.resolve('steve').ok, true); assert.strictEqual(ad.resolve('zzz').ok, false);
  assert.strictEqual(ad.create(THREE, 'shuri').ok, true); assert.strictEqual(ad.create(THREE, 'steve').via, 'asli');
  assert.strictEqual(w.UT.DuelRigs.register(), false, 'daftar dua kali tidak menggandakan pembungkus');
});
t('adapter datang belakangan: register() dipanggil ulang berhasil', () => {
  const w = boot(); assert.strictEqual(w.UT.CharacterRigAdapter, undefined);
  w.UT.CharacterRigAdapter = { resolve: () => ({ ok: false }), create: () => ({ ok: false }) };
  assert.strictEqual(w.UT.DuelRigs.register(), true); assert.strictEqual(w.UT.CharacterRigAdapter.resolve('shuri').ok, true);
});
t('terintegrasi dengan CharacterData asli: 6 rig palet utuh + 2 rig duel', () => {
  const w = { UT: {} }; w.window = w;
  const ctx = vm.createContext(Object.assign(w, { console, Math, JSON, Object, Array, document: { createElement: canvas } }));
  vm.runInContext(rd('data/inventory/character/_shared/js/character-data.js'), ctx);
  vm.runInContext(rd('src/renderers/duel-rigs.js'), ctx);
  const ad = w.UT.CharacterRigAdapter;
  ['steve', 'alex', 'creeper', 'zombie', 'skeleton', 'ender'].forEach(k => assert.strictEqual(ad.resolve(k).ok, true, k));
  assert.deepStrictEqual(Array.from(w.UT.CharacterData.list('player')).filter(k => ad.resolve(k).ok).sort(), ['alex', 'creeper', 'ender', 'skeleton', 'steve', 'zombie']);
  ['shuri', 'rajablok'].forEach(k => { assert.strictEqual(ad.resolve(k).ok, true, k); assert.strictEqual(ad.create(THREE, k).ok, true, k); });
});
t('Pillager (NPC Computer): rig pemanah bervarian, tanpa rambut/jubah/tabung panah, hidung besar, panah-lintang', () => {
  const R = boot().UT.DuelRigs;
  assert.deepStrictEqual(Array.from(R.npc), ['pillager']); assert.deepStrictEqual(Array.from(R.keys), ['shuri', 'rajablok']);   /* bukan item katalog */
  assert.strictEqual(R.resolve('pillager').ok, true); assert.strictEqual(R.resolve('pillager').kind, 'archer');
  const pl = R.create(THREE, 'pillager'), sh = R.create(THREE, 'shuri');
  assert.strictEqual(pl.ok, true); assert.ok(meshes(pl.root) >= 40 && meshes(pl.root) < meshes(sh.root), 'lebih sedikit mesh dari Shuri (tanpa rambut/jubah/quiver)');
  assert.strictEqual(pl.rig.tufts.length, 0); assert.strictEqual(pl.rig.hairOff.length, 0); assert.strictEqual(sh.rig.tufts.length, 3);
  assert.notStrictEqual(pl.rig.mats.skin.color.getHex(), sh.rig.mats.skin.color.getHex());
  pl.setPose({ hy: .4, slx: -1.2 }); pl.rig.setNock(-12);   /* tali panah-lintang ditarik di bidang x-z tanpa melempar */
  assert.ok(Math.abs(pl.rig.head.rotation.y - .4) < 1e-9);
  assert.ok(Math.abs(pl.rig.arrow.position.y - 1.9 / 16) < 1e-9, 'baut di atas rel');
  pl.dispose(); sh.dispose();
});
t('Pillager terdaftar di adapter bersama rig lain', () => {
  const w = boot(w0 => { w0.UT.CharacterRigAdapter = { resolve: k => ({ ok: k === 'steve' }), create: () => ({ ok: false }) }; });
  assert.strictEqual(w.UT.CharacterRigAdapter.resolve('pillager').ok, true); assert.strictEqual(w.UT.CharacterRigAdapter.create(THREE, 'pillager').ok, true);
});
console.log('\n' + n + ' tes duel-rigs lulus');
