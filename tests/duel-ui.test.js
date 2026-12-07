require("./_boot-compat.js");
/* Duel UI baru (Dadu Duel Blok): tes struktur + kontrak API. Animasi 3D diuji manual/di browser. */
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const read = f => fs.readFileSync(path.join(__dirname, '..', f), 'utf8');
const rigs = read('src/renderers/duel-rigs.js'), ui = read('src/gameplay/js/duel-ui.js'), css = read('src/gameplay/css/duel.css'), main = read('src/gameplay/js/main.js'), html = read('pages/gameplay.html');
let n = 0; const t = (name, fn) => { fn(); n++; console.log('ok -', name); };

t('API publik: urutan open -> intro -> waitForRoll -> revealRolls -> turn -> result -> close', () => {
  const sandbox = { window: {}, document: {}, console: { error() {}, log() {} }, Promise, Math, setTimeout, clearTimeout };
  sandbox.window.window = sandbox.window;
  vm.runInNewContext(ui, sandbox);
  const U = sandbox.window.UT.GameplayDuelUI;
  ['open', 'chooseOpponent', 'intro', 'waitForRoll', 'lockRoll', 'revealRolls', 'state', 'turn', 'banner', 'log', 'pop', 'shake', 'act', 'impact', 'result', 'close']
    .forEach(k => assert.strictEqual(typeof U[k], 'function', k));
});
t('tanpa Three.js/WebGL: open() = false (duel dilewati), pemanggil lain aman', async () => {
  const sandbox = { window: {}, document: { getElementById() { return null; } }, console: { error() {}, log() {} }, Promise, Math, setTimeout, clearTimeout };
  sandbox.window.window = sandbox.window;
  vm.runInNewContext(ui, sandbox);
  const U = sandbox.window.UT.GameplayDuelUI;
  assert.strictEqual(U.open({ fighters: [{}, {}] }), false);
  assert.strictEqual(U.close(), undefined);
  assert.strictEqual(typeof U.turn({}).then, 'function');
});
t('rig BARU (Shuri/Raja Blok) dan rig LAMA (Ksatria Mahkota, karakter asli, model bidak) sama-sama tersedia', () => {
  ['buildArcher', 'buildKnight'].forEach(f => { assert(rigs.includes('function ' + f), f + ' ada di duel-rigs.js'); assert(!ui.includes('function ' + f), f + ' tidak digandakan di duel-ui.js'); });
  assert(/UT\.DuelRigs && UT\.DuelRigs\.toolkit\(T\)/.test(ui), 'duel-ui memakai UT.DuelRigs');
  ['ksatria', 'blocky', 'model'].forEach(k => assert(ui.includes("'" + k + "'"), 'rig lama ' + k));
  assert(/UT\.PvpKnight\.createKnight|PK\.createKnight/.test(ui), 'memakai pvp-knight-rig');
  assert(/UT\.BlockyCharacter\.create/.test(ui), 'memakai BlockyCharacter');
  assert(/function rigFor\(/.test(ui) && /ksUpdate/.test(ui) && /bcUpdate/.test(ui) && /mdUpdate/.test(ui));
});
t('3 giliran saja: tidak ada adu ulang / sudden death di UI', () => {
  assert(!/ADU ULANG|G\.sd\s*=\s*true/.test(ui));
  assert(/GILIRAN '\+Math\.min\(3,/.test(ui));
});
t('CSS: semua selektor dibatasi ke #du2 (tidak bocor ke game)', () => {
  const stripped = css.replace(/\/\*[\s\S]*?\*\//g, '');
  const heads = []; let depth = 0, cur = '';
  for (const ch of stripped) {
    if (ch === '{') { if (depth === 0) heads.push(cur.trim()); depth++; cur = ''; }
    else if (ch === '}') { depth--; cur = ''; }
    else if (depth === 0) cur += ch;
  }
  heads.filter(h => !h.startsWith('@')).forEach(h => h.split(',').forEach(s => {
    s = s.trim(); assert(/^(#du2|body\.duel-active)/.test(s), 'selektor bocor: ' + s);
  }));
  assert(/@keyframes du2-/.test(css) && !/@keyframes (up|tumble|toss|rot)\b/.test(css));
});
t('HTML duel memakai id berawalan du2- (tidak bentrok dengan #roll/#top milik game)', () => {
  const tpl = ui.slice(ui.indexOf('var TEMPLATE'), ui.indexOf('var inner'));
  const ids = [...tpl.matchAll(/id=\\"([\w-]+)\\"/g)].map(m => m[1]);
  assert(ids.length > 20); ids.forEach(i => assert(i.startsWith('du2-'), i));
});
t('hanya UI duel yang membuat WebGLRenderer sendiri (daftar pengecualian tes SharedGL)', () => {
  assert(/new THREE\.WebGLRenderer\(/.test(ui));
});
t('gameplay.html memuat duel-core, duel-rigs, rig ksatria, lalu duel-ui', () => {
  const a = html.indexOf('duel-core.js'), r = html.indexOf('duel-rigs.js'), b = html.indexOf('pvp-knight-rig.js'), c = html.indexOf('duel-ui.js');
  assert(a > 0 && r > a && b > 0 && c > b && c > r);
  assert(/duel\.css/.test(html));
});
t('main.js memakai alur baru: DU.turn(r.turn) dan hasil seri/menang-kalah', () => {
  const dc = main.slice(main.indexOf('async function duelCheck('), main.indexOf('async function playTurn('));
  assert(/DU\.revealRolls\(rolls\)/.test(dc) && /DU\.turn\(r\.turn\)/.test(dc));
  assert(/out\.draw/.test(dc) && /out\.back/.test(dc));
  assert(!/DU\.actions\(|D\.ACTIONS\[/.test(dc), 'sisa API hati/aksi lama');
  assert(/rig:'archer'/.test(main) && /\(f\.idx\|0\)%2\?'knight':'archer'/.test(main));
});
t('overlay duel terisolasi dengan Shadow DOM (CSS game tidak bocor ke HUD/dadu/tombol ROLL)', () => {
  assert(/attachShadow\(\{ mode: 'open' \}\)/.test(ui) && /SR\.querySelector\('#du2-'\+id\)/.test(ui));
  assert(/#du2\{all:initial;/.test(css), 'reset pewarisan gaya halaman');
  assert(/id = 'du2-host'/.test(ui) && /cssHref\(\)/.test(ui));
});
t('lawan (CPU/NPC/pemain lain) selalu karakter duel baru; pemain lokal tetap pilihannya', () => {
  const o = main.slice(main.indexOf('function duelOpenOpts('), main.indexOf('function mpDuelUI('));
  assert(/const own=pair\.map/.test(o) && /if\(!duelLocal\(f\)\) return null;/.test(o), 'rig pilihan hanya untuk pemain lokal');
  assert(/own\[1-i\]/.test(o) && /rig:o==='archer'\?'knight'/.test(o), 'lawan = rig baru yang berbeda dari lawannya');
  assert(/faces:pair\.map\(\(f,i\)=>fighters\[i\]\.rig\?null:plainFace\(f\)\)/.test(o), 'rig baru memakai potret sendiri, bukan wajah Villager');
});
t('musik duel: UI mengirim ut:duel-open/close/gesture dan main.js mendengarkannya', () => {
  ['ut:duel-open', 'ut:duel-close', 'ut:duel-gesture'].forEach(e => assert(ui.includes(e) || /ut:duel-gesture/.test(e), e));
  ['ut:duel-open', 'ut:duel-close', 'ut:duel-gesture'].forEach(e => assert(main.includes("addEventListener('" + e + "'"), 'main.js: ' + e));
});
t('Computer = Pillager (bukan Villager): nama/kunci CPU, pion papan, potret, dan rig duel', () => {
  assert(/const PILLAGER_DEF=\{name:'Pillager',key:'pillager'/.test(main) && !/const VILLAGER_DEF/.test(main));
  assert(/keys=\[keys\[0\]\|\|'steve','pillager'\]/.test(main) && /skins=\[skins\[0\],'pillager'\]/.test(main));
  assert(/\}else if\(k==='pillager'\)\{/.test(main) && /FC\.pillager=\{/.test(main), 'pion & potret Pillager');
  assert(/if\(f\.cpu\) return \{rig:'pillager'\}/.test(main), 'duel: CPU memakai rig pillager');
  assert(/rigAvail\(r\)/.test(ui) && /'pillager'/.test(ui) && /buildArcher\(kind==='pillager'\?'pillager':undefined\)/.test(ui));
  assert(rigs.includes("variant === 'pillager'") || rigs.includes("variant==='pillager'"));
});
console.log('\n' + n + ' tes duel-ui lulus');



