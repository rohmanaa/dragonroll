/* UT.Spa: rute Lobby/Karakter jadi view di #view (tanpa iframe), rute lain lewat iframe; urutan unmount -> release -> leave -> mount; fallback bila gagal. */
const assert = require('assert');
const path = require('path');
const Spa = require(path.join(__dirname, '..', 'src/core/spa-host.js'));
let n = 0;
async function t(name, fn) { await fn(); n++; console.log('ok -', name); }
const tick = () => new Promise(r => setTimeout(r, 0));

function setup(o) {
  o = o || {};
  const log = [], ls = {}, hist = [];
  const G = {
    console: { error() {} },
    location: { search: o.search || '', pathname: '/play.html', origin: 'https://example.com' },
    document: { baseURI: 'https://example.com/' },
    sessionStorage: { getItem: k => (k === 'ut:booted' && o.booted !== false ? '1' : null) },
    matchMedia: () => ({ matches: !!o.rotated, addEventListener() {} }),
    history: { pushState(s, _t, u) { hist.push(['push', u]); }, replaceState(s, _t, u) { hist.push(['replace', u]); } },
    addEventListener(type, fn) { ls[type] = fn; },
    UT: { Session: { loggedIn: () => o.loggedIn !== false }, App: { ready: false, init(x) { log.push('app.init:' + x.page); this.ready = true; }, setPage(p) { log.push('app.setPage:' + p); } } }
  };
  const PageModule = { managed: false, mount: m => log.push('mount:' + m), unmount: m => log.push('unmount:' + m) };
  const SharedGL = { release: m => log.push('release:' + m) };
  G.setTimeout = setTimeout;
  const loader = o.loader ? o.loader(log) : { enter(name) { if (o.failEnter === name) return Promise.reject(new Error('x')); log.push('enter:' + name); return Promise.resolve(() => log.push('leave:' + name)); } };
  const view = Object.assign({ hidden: true, classList: { add() {}, remove() {}, toggle() {} } }, o.view || {}), frame = { classList: { toggle(c, on) { log.push('frame.off:' + !on); } }, contentWindow: { location: { href: 'about:blank', replace(u) { log.push('frame.go:' + u); } } } };
  const hooks = { leave: k => log.push('hook.leave:' + k), ready: (nm, v) => log.push('hook.ready:' + nm + ':' + v) };
  const spa = Spa.create({ G, PageModule, SharedGL, loader });
  spa.mount({ frame, view, hooks });
  return { spa, log, ls, hist, view, G, PageModule };
}

(async () => {
  await t('viewName/pageOf mengenali lobby, karakter, profile, dan leaderboard', () => {
    assert.strictEqual(Spa.viewName('lobby.html'), 'lobby');
    assert.strictEqual(Spa.viewName('karakter.html?x=1'), 'karakter');
    assert.strictEqual(Spa.viewName('profile.html'), 'profile');
    assert.strictEqual(Spa.viewName('leaderboard.html'), 'leaderboard');
    assert.strictEqual(Spa.viewName('tambang.html?from=profile.html'), null);   // Tambang tetap lewat iframe
    assert.strictEqual(Spa.viewName('friendship.html'), 'friendship');
    assert.strictEqual(Spa.viewName('shop.html?coin=1'), 'shop');
    assert.strictEqual(Spa.viewName('hadiah-misi.html?tab=misi'), 'hadiah-misi');
    assert.strictEqual(Spa.viewName('mail.html?from=lobby.html'), 'mail');
    assert.strictEqual(Spa.viewName('settings.html'), 'settings');
    assert.strictEqual(Spa.pageOf('hadiah-misi.html?tab=ach'), 'hadiah-misi.html');
    assert.strictEqual(Spa.viewName('mode.html'), 'mode');
    assert.strictEqual(Spa.viewName('room.html?mode=vsc'), 'room');
    assert.strictEqual(Spa.viewName('powerup.html'), null);
    assert.strictEqual(Spa.viewName('inventory.html?tab=frame'), 'inventory');
    assert.strictEqual(Spa.viewName('pet.html'), 'pet');
    assert.strictEqual(Spa.viewName('pet.html?embed=inv'), 'pet');
    assert.strictEqual(Spa.pageOf('mode.html#a'), 'mode.html');
  });
  await t('mount menandai PageModule.managed', () => { assert.strictEqual(setup().PageModule.managed, true); });
  await t('canon: inventory.html?tab=pet (atau tab terakhir = pet) -> view pet; tab lain tetap inventory', async () => {
    const { spa, log, G } = setup();
    assert.strictEqual(spa.canon('inventory.html?tab=pet'), 'pet.html');
    assert.strictEqual(spa.canon('inventory.html?tab=dadu'), 'dadu.html');
    assert.strictEqual(spa.canon('inventory.html?tab=frame'), 'frame.html');
    assert.strictEqual(spa.canon('inventory.html?tab=power'), 'inventory.html?tab=power');
    assert.strictEqual(spa.canon('inventory.html'), 'inventory.html');
    assert.strictEqual(spa.canon('lobby.html'), 'lobby.html');
    G.sessionStorage.getItem = k => (k === 'ut:booted' ? '1' : k === 'ut-inv-tab' ? 'pet' : null);
    /* tab terakhir yang diingat tidak lagi membelokkan tombol Inventory: Inventory = Power-up/Ore/Log (bukan view) */
    assert.strictEqual(spa.canon('inventory.html'), 'inventory.html');
    assert.strictEqual(spa.canon('inventory.html?tab=efek'), 'efek.html');
    assert.strictEqual(spa.canon('inventory.html?tab=dadu'), 'dadu.html');
    await spa.go('inventory.html', { history: 'none' });
    assert.ok(log.includes('enter:inventory') && !log.includes('enter:pet'));
    assert.deepStrictEqual(spa.current(), { name: 'inventory', url: 'inventory.html' });
  });
  await t('canView: syarat sesi, boot, rotasi, noframe, from=room', () => {
    assert.strictEqual(setup().spa.canView('lobby.html'), true);
    assert.strictEqual(setup({ booted: false }).spa.canView('lobby.html'), false);
    assert.strictEqual(setup({ loggedIn: false }).spa.canView('lobby.html'), false);
    assert.strictEqual(setup({ rotated: true }).spa.canView('lobby.html'), false);
    assert.strictEqual(setup({ search: '?noframe=1' }).spa.canView('lobby.html'), false);
    assert.strictEqual(setup().spa.canView('karakter.html?from=room'), false);
    assert.strictEqual(setup().spa.canView('room.html?mode=vsc'), true);
    assert.strictEqual(setup().spa.canView('powerup.html'), false);
  });
  await t('start: view untuk lobby, false untuk halaman iframe', async () => {
    const a = setup();
    assert.strictEqual(a.spa.start('powerup.html'), false);
    const b = setup();
    assert.strictEqual(b.spa.start('lobby.html'), true);
    await tick(); await tick();
    assert.ok(b.log.includes('enter:lobby') && b.log.includes('mount:lobby'));
    assert.ok(b.log.indexOf('app.init:lobby') < b.log.indexOf('mount:lobby'));
    assert.strictEqual(b.view.hidden, false);
    assert.strictEqual(b.spa.viewActive, true);
  });
  await t('pindah Lobby -> Karakter: unmount, release, leave, lalu mount; riwayat bertambah', async () => {
    const a = setup(); a.spa.start('lobby.html'); await tick(); await tick(); a.log.length = 0;
    const r = await a.spa.go('karakter.html');
    assert.strictEqual(r, true);
    const order = ['unmount:lobby', 'release:lobby', 'leave:lobby', 'enter:karakter', 'app.setPage:karakter', 'mount:karakter'];
    let last = -1; order.forEach(x => { const i = a.log.indexOf(x); assert.ok(i > last, x + ' harus setelah langkah sebelumnya: ' + a.log.join(',')); last = i; });
    assert.ok(a.hist.some(h => h[0] === 'push' && /go=karakter\.html/.test(h[1])));
  });
  await t('pindah ke halaman biasa: view dilepas, iframe dimuat', async () => {
    const a = setup(); a.spa.start('lobby.html'); await tick(); await tick(); a.log.length = 0;
    const r = await a.spa.go('powerup.html');
    assert.strictEqual(r, false);
    assert.ok(a.log.includes('unmount:lobby') && a.log.includes('frame.go:powerup.html'));
    assert.strictEqual(a.spa.viewActive, false); assert.strictEqual(a.view.hidden, true);
  });
  await t('navigasi yang kalah balapan tidak mount', async () => {
    const a = setup(); a.spa.start('lobby.html'); await tick(); await tick(); a.log.length = 0;
    const p1 = a.spa.go('karakter.html'); const p2 = a.spa.go('powerup.html');
    await Promise.all([p1, p2]); await tick();
    assert.ok(!a.log.includes('mount:karakter'), a.log.join(','));
  });
  await t('loader gagal: jatuh ke iframe dan halaman itu ditandai rusak', async () => {
    const a = setup({ failEnter: 'karakter' }); a.spa.start('lobby.html'); await tick(); await tick(); a.log.length = 0;
    await a.spa.go('karakter.html'); await tick();
    assert.ok(a.log.includes('frame.go:karakter.html'));
    assert.strictEqual(a.spa.canView('karakter.html'), false);
  });
  await t('Back/Forward (popstate) memakai url dari state tanpa menambah riwayat', async () => {
    const a = setup(); a.spa.start('lobby.html'); await tick(); await tick(); a.hist.length = 0; a.log.length = 0;
    a.ls.popstate({ state: { spa: 'karakter.html' } }); await tick(); await tick();
    assert.ok(a.log.includes('mount:karakter')); assert.strictEqual(a.hist.length, 0);
    a.log.length = 0; a.ls.popstate({ state: null }); await tick();
    assert.strictEqual(a.log.length, 0);
  });
  await t('hub: friendship/mail/settings.html dialihkan (canon) ke profile.html?tab=..., ?from= dipertahankan', () => {
    const { spa } = setup();
    assert.strictEqual(spa.canon('friendship.html'), 'profile.html?tab=teman');
    assert.strictEqual(spa.canon('mail.html?from=lobby.html'), 'profile.html?tab=pesan&from=lobby.html');
    assert.strictEqual(spa.canon('settings.html?from=shop.html%3Fcoin%3D1'), 'profile.html?tab=setelan&from=shop.html%3Fcoin%3D1');
    assert.strictEqual(spa.canon('profile.html'), 'profile.html');
    assert.strictEqual(spa.canon('profile.html?tab=pesan'), 'profile.html?tab=pesan');
    assert.strictEqual(spa.canon('shop.html'), 'shop.html');
  });
  await t('hub: go(mail.html) dari lobby memuat view "profile" (bukan "mail"); riwayat memakai URL hub', async () => {
    const a = setup(); a.spa.start('lobby.html'); await tick(); await tick(); a.log.length = 0;
    const r = await a.spa.go('mail.html?from=lobby.html');
    assert.strictEqual(r, true);
    assert.ok(a.log.includes('enter:profile') && a.log.includes('mount:profile'), a.log.join(','));
    assert.ok(!a.log.includes('enter:mail') && !a.log.includes('mount:mail'));
    assert.ok(a.hist.some(h => h[0] === 'push' && /go=profile\.html%3Ftab%3Dpesan%26from%3Dlobby\.html/.test(h[1])), JSON.stringify(a.hist));
  });
  await t('hub: saat hub terbuka, go(tab lain) pindah DI TEMPAT lewat AccountHub.handle (tanpa unmount/enter/riwayat baru)', async () => {
    const a = setup(); a.spa.start('profile.html?tab=profil'); await tick(); await tick();
    a.G.UT.AccountHub = { handle: url => { a.log.push('hub.handle:' + url); return true; } };
    a.log.length = 0; a.hist.length = 0;
    assert.strictEqual(await a.spa.go('friendship.html'), true);
    assert.deepStrictEqual(a.log, ['hub.handle:profile.html?tab=teman']);
    assert.strictEqual(a.hist.length, 0);
    a.log.length = 0;
    assert.strictEqual(await a.spa.go('settings.html'), true);
    assert.deepStrictEqual(a.log, ['hub.handle:profile.html?tab=setelan']);
  });
  await t('hub: bila AccountHub tidak menangani (atau tidak ada), go() memakai jalur normal; halaman non-hub tetap meninggalkan hub', async () => {
    const a = setup(); a.spa.start('profile.html'); await tick(); await tick();
    a.log.length = 0;
    await a.spa.go('lobby.html');
    assert.ok(a.log.includes('unmount:profile') && a.log.includes('enter:lobby'), a.log.join(','));
    const b = setup(); b.spa.start('profile.html'); await tick(); await tick();
    b.G.UT.AccountHub = { handle: () => false };
    b.log.length = 0;
    await b.spa.go('mail.html');
    assert.ok(b.log.includes('unmount:profile') && b.log.includes('enter:profile'), b.log.join(','));
  });
  await t('HP portrait: frameUrl memetakan url iframe ke shell bersarang; tanpa frameUrl url apa adanya', async () => {
    const b = setup({ rotated: true }), got = [];
    const frame = { classList: { toggle() {} }, contentWindow: { location: { href: 'about:blank', replace(u) { got.push(u); } } } };
    b.spa.mount({ frame, view: { hidden: true }, hooks: {}, frameUrl: u => 'play.html?nested=1&go=' + encodeURIComponent(u) });
    await b.spa.go('shop.html?coin=1');
    assert.deepStrictEqual(got, ['play.html?nested=1&go=shop.html%3Fcoin%3D1']);
    const c = setup({ rotated: true }), got2 = [];
    c.spa.mount({ frame: { classList: { toggle() {} }, contentWindow: { location: { href: 'about:blank', replace(u) { got2.push(u); } } } }, view: { hidden: true }, hooks: {} });
    await c.spa.go('shop.html');
    assert.deepStrictEqual(got2, ['shop.html']);
  });
  await t('shell bersarang: riwayat mempertahankan flag nested=1', async () => {
    const b = setup({ search: '?nested=1&go=lobby.html' });
    await b.spa.go('karakter.html'); await tick();
    assert.ok(b.hist.some(h => h[0] === 'push' && h[1] === 'https://example.com/play.html?nested=1&go=karakter.html'), JSON.stringify(b.hist));
  });
  await t("kind 'tab': halaman lama TIDAK dibongkar di depan; before() melepas lama & membawa bar tab, baru DOM baru dipasang", async () => {
    const bar = { id: 'ktabs' };
    let carried;
    const b = setup({
      view: { querySelector: s => (s === '#ktabs' ? bar : { style: { cssText: 'transform:scale(.5)' } }) },
      loader: log => ({ enter(name, url, view, xo) {
        log.push('enter:' + name);
        if (name === 'pet') { return Promise.resolve(() => {}); }   // halaman awal: tanpa xo
        log.push('css-ready:' + name);
        carried = xo.before(); log.push('before->' + (carried === bar ? 'bar' : String(carried)));
        log.push('insert:' + name);
        return Promise.resolve(() => log.push('leave:' + name));
      } })
    });
    await b.spa.go('pet.html'); await tick();
    b.log.length = 0;
    await b.spa.go('dadu.html', { kind: 'tab', replace: true }); await new Promise(r => setTimeout(r, 160));
    const i = k => b.log.indexOf(k);
    assert.ok(i('enter:dadu') >= 0 && i('css-ready:dadu') > i('enter:dadu'), JSON.stringify(b.log));
    assert.ok(i('unmount:pet') > i('css-ready:dadu'), 'unmount lama baru setelah CSS baru siap: ' + JSON.stringify(b.log));
    assert.ok(i('unmount:pet') < i('insert:dadu') && i('release:pet') < i('insert:dadu'), 'lama lepas sebelum DOM baru: ' + JSON.stringify(b.log));
    assert.strictEqual(carried, bar, 'bar tab dibawa');
    assert.ok(i('mount:dadu') > i('insert:dadu'), JSON.stringify(b.log));
    assert.ok(b.log.includes('hook.leave:now'), 'tanpa tirai');
  });
  console.log(n + ' tes lulus');
})().catch(e => { console.error(e); process.exit(1); });

