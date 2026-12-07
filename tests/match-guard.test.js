require("./_boot-compat.js");
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const root = path.join(__dirname, '..');
const src = fs.readFileSync(path.join(root, 'src/gameplay/js/match-guard.js'), 'utf8');
const t = (name, fn) => Promise.resolve().then(fn).then(() => console.log('ok - ' + name));

function env(opts) {
  opts = opts || {};
  const store = {}, listeners = {}, calls = [], timers = [];
  const els = [];
  const doc = {
    baseURI: 'http://x/', head: { appendChild() {} }, documentElement: { appendChild() {} },
    body: { appendChild(e) { els.push(e); } },
    getElementById(id) { return els.find(e => e.id === id) || null; },
    querySelector() { return null; },
    createElement() { const e = { id: '', style: {}, remove() { const i = els.indexOf(e); if (i > -1) els.splice(i, 1); }, querySelector() { return { textContent: '', addEventListener() {} }; }, setAttribute() {}, addEventListener() {} }; return e; }
  };
  const win = {
    document: doc, UT: {},
    localStorage: { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v); }, removeItem: k => { delete store[k]; } },
    addEventListener: (n, f) => { (listeners[n] = listeners[n] || []).push(f); },
    PlayerData: { serverMode: () => opts.server !== false, profile: () => ({ name: 'Aa' }) }
  };
  win.UT.Multiplayer = { RoomService: { submitMatchResult: async o => { calls.push(o); return { ok: true, xp_gain: 12 }; } } };
  const ctx = vm.createContext({ window: win, document: doc, console, setInterval: (f) => { timers.push(f); return timers.length; }, clearInterval() {}, Date, JSON, Promise, URL, Number, Math });
  vm.runInContext(src, ctx);
  return { win, store, listeners, calls, MG: win.UT.GameplayMatchGuard, els };
}
const KEY = 'ut-cpu-active';

(async () => {
  await t('begin menandai match aktif; end menghapusnya (selesai normal)', () => {
    const e = env(); e.MG.provide(() => ({ moved: true })); e.MG.begin('abc');
    assert.strictEqual(JSON.parse(e.store[KEY]).token, 'abc');
    e.MG.end(); assert.ok(!(KEY in e.store));
  });
  await t('pagehide (bukan bfcache) menandai gone; tab lain melaporkan sebagai KALAH sekali', async () => {
    const a = env(); a.MG.provide(() => ({ moved: true, players: 2, ms: { dice: 5 } })); a.MG.begin('tok1');
    a.listeners.pagehide.forEach(f => f({ persisted: false }));
    const saved = a.store[KEY]; assert.ok(JSON.parse(saved).gone > 0);
    const b = env(); b.store[KEY] = saved;
    assert.strictEqual(b.MG.reportAbandoned(), true);
    await new Promise(r => setTimeout(r, 20));
    assert.strictEqual(b.calls.length, 1);
    assert.strictEqual(b.calls[0].matchId, 'cpu:tok1'); assert.strictEqual(b.calls[0].won, false); assert.strictEqual(b.calls[0].mode, 'cpu');
    assert.ok(!(KEY in b.store), 'tanda dihapus setelah dilaporkan');
    assert.strictEqual(b.MG.reportAbandoned(), false, 'tidak dilaporkan dua kali');
  });
  await t('bfcache (persisted) tidak dianggap ditinggalkan', () => {
    const a = env(); a.MG.provide(() => ({ moved: true })); a.MG.begin('tok2');
    a.listeners.pagehide.forEach(f => f({ persisted: true }));
    assert.strictEqual(JSON.parse(a.store[KEY]).gone, 0);
  });
  await t('match yang masih hidup (ping baru) tidak dilaporkan; yang basi dilaporkan', async () => {
    const e = env(); e.store[KEY] = JSON.stringify({ token: 'live', ping: Date.now(), gone: 0, moved: true });
    assert.strictEqual(e.MG.reportAbandoned(), false); assert.ok(KEY in e.store);
    e.store[KEY] = JSON.stringify({ token: 'old', ping: Date.now() - 4 * 60 * 1000, gone: 0, moved: true });
    assert.strictEqual(e.MG.reportAbandoned(), true);
  });
  await t('belum ada giliran jalan / tanpa akun login: tanda dibuang tanpa dilaporkan', async () => {
    const e = env(); e.store[KEY] = JSON.stringify({ token: 'x', ping: 0, gone: 1, moved: false });
    assert.strictEqual(e.MG.reportAbandoned(), false); assert.ok(!(KEY in e.store));
    const g = env({ server: false }); g.store[KEY] = JSON.stringify({ token: 'y', ping: 0, gone: 1, moved: true });
    assert.strictEqual(g.MG.reportAbandoned(), false); assert.strictEqual(g.calls.length, 0);
  });
  await t('begin sesi baru melaporkan sisa match lama lebih dulu lalu menandai token baru', async () => {
    const e = env(); e.MG.provide(() => ({ moved: true }));
    e.store[KEY] = JSON.stringify({ token: 'lama', ping: 0, gone: 5, moved: true, players: 2 });
    e.MG.begin('baru'); await new Promise(r => setTimeout(r, 20));
    assert.strictEqual(e.calls[0].matchId, 'cpu:lama'); assert.strictEqual(JSON.parse(e.store[KEY]).token, 'baru');
  });
  await t('main.js memanggil begin (CPU) dan end (finishGame); boot memuat modul', () => {
    const main = fs.readFileSync(path.join(root, 'src/gameplay/js/main.js'), 'utf8');
    assert.ok(/MG\.begin\(MATCH_TOKEN\)/.test(main)); assert.ok(/function finishGame\(p,fromRemote\)\{\s*try\{ if\(UT\.GameplayMatchGuard\) UT\.GameplayMatchGuard\.end\(\)/.test(main));
    assert.ok(fs.readFileSync(path.join(root, 'src/boot/gameplay-boot.js'), 'utf8').includes("gameplay/js/match-guard.js"));
    assert.ok(fs.readFileSync(path.join(root, 'src/boot/play-boot.js'), 'utf8').includes("gameplay/js/match-guard.js"));
  });
  await t('laporan TIDAK membuat dialog sendiri: tanpa penyaji disimpan (pending), lalu ditampilkan lewat modal hasil gameplay saat setUI didaftarkan', async () => {
    const e = env(); e.store[KEY] = JSON.stringify({ token: 'lama', ping: 0, gone: 5, moved: true, players: 2 });
    assert.strictEqual(e.MG.reportAbandoned(), true);
    assert.strictEqual(e.els.length, 0, 'tidak ada elemen dialog (#ut-mg) yang dibuat');
    await new Promise(r => setTimeout(r, 20));
    const pend = JSON.parse(e.store[e.MG._pendingKey]);
    assert.strictEqual(pend.won, false); assert.ok(/dihitung kalah/.test(pend.text)); assert.ok(/Tercatat kalah/.test(pend.result), 'hasil server ikut diperbarui di antrean');
    const shown = [];
    e.MG.setUI(o => { shown.push(o); return { textContent: '' }; });
    assert.strictEqual(shown.length, 1); assert.strictEqual(shown[0].title, 'Kamu kalah');
    assert.ok(!(e.MG._pendingKey in e.store), 'antrean dikosongkan setelah ditampilkan');
  });
  await t('dengan penyaji terdaftar, laporan langsung dipakai & baris hasil diperbarui lewat objek yang dikembalikan', async () => {
    const e = env(); const out = { textContent: '' }; const got = [];
    e.MG.setUI(o => { got.push(o); return out; });
    e.store[KEY] = JSON.stringify({ token: 'x1', ping: 0, gone: 5, moved: true, players: 2 });
    assert.strictEqual(e.MG.reportAbandoned(), true); await new Promise(r => setTimeout(r, 20));
    assert.strictEqual(got.length, 1); assert.ok(/Tercatat kalah/.test(out.textContent));
    assert.ok(!(e.MG._pendingKey in e.store));
  });
  await t('main.js & gameplay.html: modal hasil #win dipakai untuk laporan (ada tombol OK, mode win-result--report)', () => {
    const main = fs.readFileSync(path.join(root, 'src/gameplay/js/main.js'), 'utf8'), html = fs.readFileSync(path.join(root, 'pages/gameplay.html'), 'utf8');
    assert.ok(/UT\.GameplayMatchGuard\.setUI\(showMatchReport\)/.test(main)); assert.ok(/classList\.add\('win-result--report'\)/.test(main));
    assert.ok(/id="btnReportOk"/.test(html));
  });
})().catch(e => { console.error(e); process.exit(1); });
