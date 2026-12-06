/* Cek "aset sudah tersimpan?" membaca daftar kunci cache SEKALI (bukan caches.match per URL: ~24 dtk untuk 1.183 aset di uji ukur). */
const assert = require('assert');
let matchCalls = 0;
function load(fakeCaches) {
  global.window = global;
  global.location = { origin: 'https://g.test', href: 'https://g.test/' };
  Object.defineProperty(global, 'localStorage', { configurable: true, value: { getItem: () => null, setItem() {} } });
  Object.defineProperty(global, 'caches', { configurable: true, value: fakeCaches });
  global.requestAnimationFrame = f => setTimeout(() => f(0), 0);
  global.fetch = async () => ({ ok: false });
  delete require.cache[require.resolve('../src/boot/preloader.js')];
  require('../src/boot/preloader.js');
  return global.UT_Preload;
}
const req = u => ({ url: 'https://g.test/' + u });
(async () => {
  const store = { 'ut-media': ['assets/img/a.webp', 'assets/audio/b.mp3'], 'ut-pwa-v1': ['src/x.js?v=3', 'pages/p.html'] };
  const P = load({
    keys: async () => Object.keys(store),
    open: async n => ({ keys: async () => store[n].map(req) }),
    match: async () => { matchCalls++; return undefined; }
  });
  const list = ['assets/img/a.webp', 'assets/img/zzz.webp', 'assets/audio/b.mp3', 'src/x.js', 'src/x.js?v=9', 'pages/p.html', 'src/none.js', 'https://cdn.other.com/lib.js'];
  const flags = await P._cachedFlags(list);
  assert.deepStrictEqual(flags, [true, false, true, true, true, true, false, false], 'media = URL persis; kode = abaikan query; luar origin = false');
  assert.strictEqual(matchCalls, 0, 'tidak memakai caches.match per URL');
  /* cadangan: bila caches.keys tidak ada -> jalur lama per-URL tetap benar */
  const P2 = load({ match: async u => (u === 'a.js' ? {} : undefined) });
  assert.deepStrictEqual(await P2._cachedFlags(['a.js', 'b.js']), [true, false]);
  console.log('ok - preloader: cek cache cepat (kunci dibaca sekali), hasil sama dengan jalur lama, ada cadangan');
})().catch(e => { console.error(e); process.exit(1); });
