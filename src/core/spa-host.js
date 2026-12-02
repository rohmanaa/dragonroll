/* SPA Host (tahap 2) — shell play.html merender halaman "view" (Lobby, Karakter) langsung di #view tanpa iframe,
   sehingga pindah Lobby <-> Karakter tidak memuat ulang dokumen, three.min.js, maupun membuat konteks WebGL baru.
   Halaman lain tetap berjalan di <iframe id="f"> (jalur lama) sampai tahap 3.

   API (UT.Spa):
     mount({frame, view, hooks}) -> pasang shell (dipanggil play.js)          hooks: { leave(kind), ready(name, isView), cover(), reveal() }
       cover() -> Promise saat layar sudah gelap (hanya bila leave() mengembalikan 'delay'); reveal() dipanggil setelah view siap. Untuk iframe, reveal diurus pemasang (event load).
     start(url)                  -> true bila url dirender sebagai view; false = pemanggil memuat url di iframe
     go(url, opts)               -> pindah rute; view atau iframe. opts: {replace, history:'none', kind}   kind: 'now' (tanpa tirai) | 'quiet' | 'tab' (pindah tab satu halaman bertab: isi memudar, bar tab tetap)
     canView(url) · viewName(url) · viewActive · page · current()
   Syarat view: halaman terdaftar (VIEWS), sudah lewat splash + login (sama dengan boot-guard), bukan ?noframe=1, bukan ?from=room,
   dan viewport tidak sedang diputar (HP portrait: play.html memutar iframe 90°, trik itu tidak bisa dipakai untuk view -> tetap iframe).
   Skrip klasik; dapat dimuat di browser (window.UT.Spa) maupun Node (module.exports) untuk tes; create(deps) menerima stub. */
(function (root, factory) {
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) { root.UT = root.UT || {}; root.UT.Spa = api; }
})(typeof window !== 'undefined' ? window : null, function () {
  'use strict';

  var VIEWS = { 'lobby.html': 'lobby', 'karakter.html': 'karakter', 'profile.html': 'profile', 'friendship.html': 'friendship', 'shop.html': 'shop', 'mode.html': 'mode', 'hadiah-misi.html': 'hadiah-misi', 'mail.html': 'mail', 'settings.html': 'settings', 'leaderboard.html': 'leaderboard', 'room.html': 'room', 'inventory.html': 'inventory', 'pet.html': 'pet', 'frame.html': 'frame', 'efek.html': 'efek', 'dadu.html': 'dadu' };
    var HUB_TABS = { 'friendship.html': 'teman', 'mail.html': 'pesan', 'settings.html': 'setelan' };   // halaman yang kini panel di hub profile.html
    var INV_VIEW_TABS = { frame: 'frame.html', dadu: 'dadu.html', efek: 'efek.html', pet: 'pet.html' };   // tab Inventory yang sudah jadi view (sinkron dengan UT.InvTabs.VIEW_TABS)
  var BASE_CSS = ['src/styles/common.css'];                       // halaman biasa memuat ini lewat UT.PageShell.renderBase()
  var SKIP_JS = /(^|\/)(page-shell|hub-redirect|room-modal-bridge|inventory-bridge|frame-guard|boot-guard)\.js$/;
  var ROTATED = '(orientation:portrait) and (pointer:coarse)';    // sama dengan aturan rotasi di play.css

  /* Skrip yang sudah di-import src/boot/play-boot.js (ES module, tidak tercatat di document.scripts). Tanpa daftar ini loader memuatnya
     lagi sebagai skrip klasik: registry PageModule tertimpa dan modul halaman ter-mount di halaman yang salah. Ditandai dengan <script type="text/plain">
     (tidak diunduh/dijalankan) supaya semua pemuat (spa-host, account-hub) melihatnya di document.scripts. Samakan dengan play-boot.js. */
  var SHELL_JS = ['src/core/page-shell.js','src/stores/item-catalog.js','src/stores/player-data.js','src/core/page-module.js','src/core/shared-gl.js','src/core/pretty-url.js','src/core/pages.js','src/core/spa-host.js','src/views/gameplay-loading.js','src/systems/ambience.js','src/systems/graphics-auto.js','src/views/play.js'];
  var keptUrl = Object.create(null);   // href gambar yang sudah dipegang/didekode di latar (diisi retain() di pemuat, dibaca settle() di host)
  function pageOf(url) {
    var m = /^([A-Za-z0-9_-]+\.html)(?:[?#]|$)/.exec(String(url || ''));
    return m ? m[1] : '';
  }
  function viewName(url) { return VIEWS[pageOf(url)] || null; }

  /* ================= loader browser: ambil HTML halaman, pasang CSS/DOM/skrip ================= */
  function makeLoader(G) {
    var D = G.document, cache = {}, scripts = Object.create(null);

    /* basis = baseURI (<base href="/">), BUKAN location.href: di pretty URL (/token/halaman/uuid/) location.href membuat kunci skrip berbeda tiap rute -> skrip inti dimuat/dijalankan ulang (registry modul hilang) */
    function base() { return (G.document && G.document.baseURI) || G.location.href; }
    if (Array.prototype.some.call(D.scripts || [], function (s) { return /\/play-boot\.js(\?|$)/.test(s.src || ''); })) SHELL_JS.forEach(function (src) {
      var m = D.createElement('script'); m.type = 'text/plain'; m.src = src; D.head.appendChild(m);
    });
    function key(src) { try { return new G.URL(src, base()).pathname; } catch (e) { return src; } }
    Array.prototype.forEach.call(D.scripts || [], function (s) { if (s.src) scripts[key(s.src)] = Promise.resolve(); });

    function parse(html) {
      var doc = new G.DOMParser().parseFromString(html, 'text/html');
      var p = { css: [], styles: [], js: [], mods: {}, sbg: null, html: '', cls: '', title: doc.title || '' };
      Array.prototype.forEach.call(doc.querySelectorAll('head link[rel~="stylesheet"], head style, head script[src], body script[src]'), function (el) {
        var tag = el.tagName;
        if (tag === 'LINK') { p.css.push(el.getAttribute('href')); return; }
        if (tag === 'STYLE') { p.styles.push(el.textContent); return; }
        var src = el.getAttribute('src');
        if (SKIP_JS.test(src.split('?')[0])) return;
        if (/(^|\/)scene-bg\.js$/.test(src.split('?')[0]) && el.hasAttribute('data-auto')) {
          var c = { preset: el.getAttribute('data-preset') || 'full' };
          [['data-lights', 'lights'], ['data-clouds-set', 'cloudSet'], ['data-cloud-slow', 'cloudSlow'], ['data-image', 'image'], ['data-image-day', 'imageDay'], ['data-image-night', 'imageNight']].forEach(function (a) {
            if (el.getAttribute(a[0])) c[a[1]] = el.getAttribute(a[0]);
          });
          p.sbg = c;
        }
        if ((el.getAttribute('type') || '').toLowerCase() === 'module') p.mods[src] = 1;   // ES module: dimuat lewat import(), bukan <script> klasik
        p.js.push(src);
      });
      Array.prototype.forEach.call(doc.body.querySelectorAll('script'), function (s) { s.parentNode.removeChild(s); });
      p.html = doc.body.innerHTML;
      p.cls = doc.body.className || '';
      return p;
    }

    function fetchPage(page) {
      if (cache[page]) return Promise.resolve(cache[page]);
      return G.fetch(G.UT && G.UT.Pages ? G.UT.Pages.url(page) : page).then(function (r) {
        if (!r.ok) throw new Error('HTTP ' + r.status + ' ' + page);
        return r.text();
      }).then(function (html) { return (cache[page] = parse(html)); });
    }

    function inDoc(k) {   // skrip yang sudah ada di dokumen (mis. dimuat dinamis oleh halaman) tidak diunduh ulang
      return Array.prototype.some.call(D.scripts || [], function (s) { return s.src && key(s.src) === k; });
    }

    function loadScripts(list, mods) {
      var ps = [];
      mods = mods || {};
      list.forEach(function (src) {
        var k = key(src);
        if (!scripts[k] && mods[src]) {
          scripts[k] = import(new G.URL(src, base()).href).catch(function (e) {
            delete scripts[k]; if (G.console) console.warn('[Spa] gagal memuat modul', src, e);
          });
        } else if (!scripts[k] && inDoc(k)) {
          scripts[k] = Promise.resolve();
        }
        if (!scripts[k]) {
          scripts[k] = new Promise(function (res) {
            var s = D.createElement('script');
            s.src = src; s.async = false;                  // unduh paralel, eksekusi berurutan
            s.onload = res;
            s.onerror = function () { delete scripts[k]; if (G.console) console.warn('[Spa] gagal memuat', src); res(); };
            D.head.appendChild(s);
          });
        }
        ps.push(scripts[k]);
      });
      return Promise.all(ps);
    }

    /* enter: pasang CSS (tunggu siap) -> DOM -> skrip. Hasil: fungsi leave() yang melepas CSS/DOM/kelas body/latar. */
    function enter(name, url, view, xo) {
      return fetchPage(pageOf(url)).then(function (p) {
        var nodes = [], waits = [], added = [], sbg = null;
        BASE_CSS.concat(p.css).forEach(function (href) {
          var l = D.createElement('link');
          l.rel = 'stylesheet'; l.href = href; l.setAttribute('data-spa', name);
          waits.push(new Promise(function (r) { l.onload = l.onerror = r; G.setTimeout(r, 4000); }));
          D.head.appendChild(l); nodes.push(l);
        });
        p.styles.forEach(function (css) {
          var s = D.createElement('style'); s.setAttribute('data-spa', name); s.textContent = css;
          D.head.appendChild(s); nodes.push(s);
        });
        function leave() {
          if (sbg && sbg.destroy) { try { sbg.destroy(); } catch (e) { /* abaikan */ } }
          view.innerHTML = '';
          added.forEach(function (c) { D.body.classList.remove(c); });
          nodes.forEach(function (n) { if (n.parentNode) n.parentNode.removeChild(n); });
        }
        return Promise.all(waits).then(function () {
          /* pindah tab (xo.before): CSS baru sudah siap -> lepas halaman lama & pasang DOM baru dalam SATU langkah sinkron, dan bawa bar tab
             (#ktabs) ke #stage baru supaya bar tidak hilang/berkedip. before() === false = dibatalkan (navigasi lebih baru). */
          var carry = null, oldCss = '';
          if (xo && xo.before) {
            carry = xo.before();
            if (carry === false) { nodes.forEach(function (n) { if (n.parentNode) n.parentNode.removeChild(n); }); return null; }
            oldCss = (xo.stageCss && xo.stageCss()) || '';
          }
          view.innerHTML = p.html;
          if (carry) { var st = view.querySelector('#stage'); if (st) { if (oldCss) st.style.cssText = oldCss; st.appendChild(carry); } }
          (p.cls || '').split(/\s+/).filter(Boolean).forEach(function (c) { if (!D.body.classList.contains(c)) { D.body.classList.add(c); added.push(c); } });
          return loadScripts(p.js, p.mods).then(function () { return 1; });
        }).then(function (go) {
          if (go === null) return null;
          /* resource-bar.js hanya mengisi [data-rbar] saat pertama dimuat; DOM view yang dipasang sesudahnya harus diisi di sini
             sebelum modul halaman di-mount (kalau tidak #v-em / #v-co belum ada) */
          var H = G.UT && G.UT.Hud;
          if (H && H.has && H.has('resource-bar')) H.get('resource-bar').hydrate(view);
          if (p.sbg && G.UT && G.UT.SceneBG) sbg = G.UT.SceneBG.mount(view, p.sbg);
          if (p.title) D.title = p.title;
          return leave;
        });
      });
    }
    /* prepare: siapkan halaman SEBELUM dibuka (ambil+parse HTML, unduh+jalankan skrip). Aman: skrip halaman hanya mendefinisikan modul
       (PageModule.managed=true -> tidak mount); DOM dan CSS baru dipasang saat enter(). */
    function prepare(page) {
      return fetchPage(page).then(function (p) { warmCss(p); warmImgs(p); return loadScripts(p.js, p.mods); });
    }
    /* Menyimpan di cache (fetch) saja TIDAK cukup: gambar masih harus didekode + dilukis saat halaman dibuka, sehingga tetap muncul menyusul.
       Di sini gambar halaman (<img> di HTML + url() di CSS) dibuat sebagai objek Image dan didekode di latar; referensinya DIPEGANG supaya
       hasil dekode tetap di memori sampai halaman dibuka (batas KEEP_MAX agar memori HP aman). */
    var kept = [], KEEP_MAX = 500;
    function retain(href) {
      if (!href || keptUrl[href] || kept.length >= KEEP_MAX || !G.Image) return;
      keptUrl[href] = 1;
      try { var im = new G.Image(); im.decoding = 'async'; im.src = href; kept.push(im); if (im.decode) im.decode().catch(function () {}); } catch (e) { /* abaikan */ }
    }
    function warmImgs(p) {
      try {
        var c = G.navigator && G.navigator.connection; if (c && (c.saveData || /(^|-)2g$/.test(c.effectiveType || ''))) return;
        var re = /<img\b[^>]*?\bsrc\s*=\s*(["'])([^"']+)\1/gi, m;
        while ((m = re.exec(p.html || ''))) { if (/^(data:|https?:|\/\/)/i.test(m[2])) continue; try { retain(new G.URL(m[2], base()).href); } catch (e) { /* abaikan */ } }
      } catch (e) { /* abaikan */ }
    }
    /* Hangatkan CSS halaman + aset url() di dalamnya (bingkai, latar, font) ke cache service worker SEBELUM halaman dibuka:
       saat enter() memasang <link>, CSS-nya sudah di cache (tanpa tunggu jaringan) dan gambar/font CSS tidak muncul belakangan. Idle, dilewati bila Save-Data. */
    var warmed = {};
    function warmCss(p) {
      try { var c = G.navigator && G.navigator.connection; if (c && (c.saveData || /(^|-)2g$/.test(c.effectiveType || ''))) return; } catch (e) {}
      (p.css || []).forEach(function (href) {
        var u; try { u = new G.URL(href, base()); } catch (e) { return; }
        if (u.origin !== G.location.origin || warmed[u.pathname]) return;
        warmed[u.pathname] = 1;
        G.fetch(u.href).then(function (r) { return r.ok ? r.text() : ''; }).then(function (txt) {
          var re = /url\(\s*(['"]?)([^'")]+)\1\s*\)/g, m, n = 0;
          while ((m = re.exec(txt)) && n < 80) {
            if (/^(data:|https?:|\/\/|#)/i.test(m[2]) || !/\.(webp|png|jpe?g|svg|woff2)([?#]|$)/i.test(m[2])) continue;
            var a; try { a = new G.URL(m[2], u.href); } catch (e) { continue; }
            if (a.origin !== G.location.origin || warmed[a.pathname]) continue;
            warmed[a.pathname] = 1; n++; if (/\.(woff2)([?#]|$)/i.test(a.pathname)) G.fetch(a.href).catch(function () {}); else retain(a.href);
          }
        }).catch(function () {});
      });
    }
    return { enter: enter, prepare: prepare };
  }

  /* ================= host ================= */
  function create(deps) {
    deps = deps || {};
    var G = deps.G || (typeof window !== 'undefined' ? window : globalThis);
    var UT = function () { return G.UT || {}; };
    var PM = function () { return deps.PageModule || UT().PageModule; };
    var GL = function () { return deps.SharedGL || UT().SharedGL; };

    var frame = null, view = null, hooks = {}, loader = deps.loader || null, frameUrl = null;
    var navId = 0, current = null, initialUrl = '', broken = {};   // broken: halaman yang gagal jadi view -> selamanya lewat iframe (cegah loop frame-guard)
    var api = { viewActive: false, page: '' };

    function warn(msg, e) { try { (G.console || console).error(msg, e); } catch (_) { /* abaikan */ } }

    function supported() {
      try { if (G.matchMedia && G.matchMedia(ROTATED).matches) return false; } catch (e) { /* abaikan */ }
      try {
        if (/[?&]noframe=1/.test(G.location.search || '')) return false;
        if (G.sessionStorage.getItem('ut:booted') !== '1') return false;               // sama dengan boot-guard
        if (!(UT().Session && UT().Session.loggedIn())) return false;
      } catch (e) { return false; }
      return true;
    }
    function canView(url) { return !!viewName(url) && !broken[pageOf(url)] && !/[?&]from=room(&|$)/.test(String(url)) && supported(); }

    /* fade-in sinematik setelah splash (flag ut:fadein): logikanya ada di boot-guard.js; di halaman iframe ia jalan sendiri, di view dipanggil di sini */
    function playFadeIn() {
      try {
        if (!G.document || G.sessionStorage.getItem('ut:fadein') !== '1') return;
        var s = G.document.createElement('script'); s.src = 'src/boot/boot-guard.js'; G.document.head.appendChild(s);
      } catch (e) { /* abaikan */ }
    }

    function frameName() {
      try { return (frame.contentWindow.location.pathname.split('/').pop() || ''); } catch (e) { return ''; }
    }
    function blankFrame() {
      if (!frame) return;
      try { if (frame.contentWindow.location.href !== 'about:blank') frame.contentWindow.location.replace('about:blank'); }
      catch (e) { try { frame.src = 'about:blank'; } catch (_) { /* abaikan */ } }
    }
    function showFrame(on) { if (frame) frame.classList.toggle('off', !on); }
    function showView(on) { if (view) view.hidden = !on; }

    /* "Tertahan" (class .pending = opacity 0, tetap punya layout): view dipasang + modulnya di-mount DI BALIK layar, baru ditampilkan setelah gambar
       (<img> dan url() di CSS: latar, bingkai) selesai diunduh + didekode, maksimal SETTLE_CAP ms. Tanpa ini view tampil dulu lalu gambar/bingkai
       muncul menyusul satu per satu (terlihat berantakan sebelum rapi). Dilewati bila tidak ada DOM (tes Node). */
    var SETTLE_CAP = 1200, bgDone = Object.create(null);
    function bgUrls(el) {
      var out = [];
      try {
        var cs = G.getComputedStyle(el);
        [cs.backgroundImage, cs.borderImageSource, cs.webkitMaskImage].forEach(function (v) {
          if (!v || v === 'none') return;
          var re = /url\(\s*(['"]?)([^'")]+)\1\s*\)/g, m;
          while ((m = re.exec(v))) if (!/^data:/i.test(m[2])) out.push(m[2]);
        });
      } catch (e) { /* abaikan */ }
      return out;
    }
    function pendingImages(withDecode, root) {
      root = root || view;
      var waits = [], seen = Object.create(null);
      function add(src) {
        if (!src || seen[src] || bgDone[src]) return;
        seen[src] = 1;
        waits.push(new Promise(function (res) {
          var im = new G.Image();
          im.onload = im.onerror = function () { bgDone[src] = 1; res(); };
          im.src = src;
          if (im.complete) { bgDone[src] = 1; res(); }
        }));
      }
      Array.prototype.forEach.call(root.querySelectorAll('img'), function (i) {
        if (!i.complete && i.src) waits.push(new Promise(function (res) { i.addEventListener('load', res, { once: true }); i.addEventListener('error', res, { once: true }); }));
        else if (withDecode && i.decode && i.src && !keptUrl[i.src]) waits.push(i.decode().catch(function () {}));
      });
      var els = root.querySelectorAll('*'), n = Math.min(els.length, 800);
      for (var k = 0; k < n; k++) bgUrls(els[k]).forEach(function (u) { try { add(new G.URL(u, G.document.baseURI).href); } catch (e) { /* abaikan */ } });
      return waits;
    }
    function settle(root) {
      root = root || view;
      if (!G.document || !root || !root.querySelectorAll || !G.Image || !G.getComputedStyle) return Promise.resolve();
      var t0 = Date.now();
      function pass(n) {
        var w = pendingImages(n === 0, root);
        if (!w.length || n >= 3 || Date.now() - t0 > SETTLE_CAP) return Promise.resolve();
        return Promise.all(w).then(function () {
          return new Promise(function (r) { (G.requestAnimationFrame || G.setTimeout)(function () { r(); }, 16); });
        }).then(function () { return pass(n + 1); });   // modul mungkin menambah DOM/gambar baru
      }
      return Promise.race([pass(0).then(function () { return fontsReady(root); }), new Promise(function (r) { G.setTimeout(r, SETTLE_CAP); })]);
    }
    /* Font halaman (font-display:block) baru diunduh saat teks yang memakainya ditata. Tanpa menunggu ini tirai terbuka saat teks (label tombol, judul)
       masih tak terlihat lalu muncul menyusul = tampak seperti CSS baru dimuat. Paksa layout dulu supaya font yang dipakai mulai diunduh, lalu tunggu. */
    function fontsReady(root) {
      var F = G.document && G.document.fonts;
      if (!F || !F.ready) return Promise.resolve();
      try { void root.offsetHeight; } catch (e) { /* abaikan */ }
      return new Promise(function (r) { (G.requestAnimationFrame || G.setTimeout)(function () { r(); }, 16); }).then(function () { return F.status === 'loading' ? F.ready : null; }).then(function () {}, function () {});
    }
    function hold(on) { try { if (view && view.classList) view.classList.toggle('pending', !!on); } catch (e) { /* abaikan */ } }
    /* Pindah tab dalam satu halaman bertab (kind 'tab', mis. Koleksi): bar tab tidak ikut disembunyikan; hanya isi halaman yang memudar keluar/masuk. */
    var tabTimer = 0;
    function holdTab(on) {
      try {
        if (!view || !view.classList) return;
        G.clearTimeout(tabTimer);
        if (on) { view.classList.add('kt', 'kt-hold'); return; }
        view.classList.remove('kt-hold');
        tabTimer = G.setTimeout(function () { view.classList.remove('kt'); }, 400);
      } catch (e) { /* abaikan */ }
    }

    function pushHistory(url, opts) {
      if (opts.history === 'none') return;
      var nested = /[?&]nested=1(&|$)/.test(G.location.search || '');
      var link;
      if (G.UT && G.UT.PrettyUrl && G.UT.PrettyUrl.shouldUsePretty()) {
        var page = pageOf(url);
        var token = G.UT.PrettyUrl.getToken();
        var uuid = G.UT.PrettyUrl.genUuid();
        link = G.UT.PrettyUrl.buildUrl(page, token, uuid);
        if (nested) link += '?nested=1';
      } else {
        var base = G.document && G.document.baseURI ? G.document.baseURI : (G.location.origin + '/');
        link = base + 'play.html?' + (nested ? 'nested=1&' : '') + 'go=' + encodeURIComponent(url);
      }
      try {
        if (opts.replace) G.history.replaceState({ spa: url }, '', link);
        else G.history.pushState({ spa: url }, '', link);
      } catch (e) { /* abaikan */ }
    }

    /* lepas view aktif: unmount modul -> lepas renderer bersama -> buang CSS/DOM halaman */
    function teardown(keepView) {
      var c = current;
      if (!c) return;
      current = null;
      try { PM().unmount(c.name); } catch (e) { warn('[Spa] unmount gagal', e); }
      try { GL().release(c.name); } catch (e) { warn('[Spa] release GL gagal', e); }
      try { c.leave(); } catch (e) { warn('[Spa] leave gagal', e); }
      hold(false); if (!keepView) showView(false);
    }

    function enterFrame(url) {
      api.viewActive = false; api.page = pageOf(url);
      holdTab(false);
      showFrame(true);
      if (!frame) return;
      var u = frameUrl ? frameUrl(url) : (G.UT && G.UT.Pages ? G.UT.Pages.url(url) : url);   // HP portrait: iframe memuat shell bersarang (play.html?nested=1&go=...)
      try { frame.contentWindow.location.replace(u); } catch (e) { frame.src = u; }   // replace: tidak menambah riwayat sendiri
    }

    function enterView(name, url, id, tabKind) {
      api.viewActive = true; api.page = pageOf(url);
      blankFrame(); showFrame(false);
      if (!loader) loader = makeLoader(G);
      var xo = null;
      if (tabKind) xo = {
        stageCss: function () { var st = view.querySelector('#stage'); return st ? st.style.cssText : ''; },
        before: function () {
          if (id !== navId) return false;
          var bar = view.querySelector('#ktabs');   /* bar tab dibawa ke halaman baru (dilepas dari DOM lama oleh unmount/leave, referensi tetap kita pegang) */
          teardown(true);
          return bar || null;
        }
      };
      return loader.enter(name, url, view, xo).then(function (leave) {
        if (!leave) return;
        if (id !== navId) { leave(); return; }
        current = { name: name, url: url, leave: leave };
        if (tabKind) holdTab(true); else hold(true);
        showView(true);
        var A = UT().App;
        if (A) { if (!A.ready) A.init({ page: name }); else if (A.setPage) A.setPage(name); }
        PM().mount(name);
        playFadeIn();
        if (hooks.ready) hooks.ready(name, true);
        function show() { if (id !== navId) return; hold(false); holdTab(false); if (hooks.reveal) hooks.reveal(); }
        settle().then(show, show);
      }).catch(function (e) {
        if (id !== navId) return;
        warn('[Spa] view gagal, pakai iframe', e);
        broken[pageOf(url)] = 1;
        teardown();
        enterFrame(url);
      });
    }

    /* inventory.html bagi tab yang sudah jadi view (Pet) = langsung view-nya: tab dari ?tab=, atau tab terakhir (sessionStorage) bila tanpa ?tab= */
    /* Profil · Teman · Pesan · Pengaturan = SATU halaman (hub profile.html, modul 'profile'): friendship/mail/settings.html dialihkan ke
       profile.html?tab=... (mempertahankan ?from=). Sinkron dengan UT.AccountHub.canon. */
    function hubCanon(url) {
      var tab = HUB_TABS[pageOf(url)];
      if (!tab) return url;
      var m = /[?&]from=([^&#]*)/.exec(String(url));
      return 'profile.html?tab=' + tab + (m ? '&from=' + m[1] : '');
    }
    function canon(url) {
      url = hubCanon(url);
      if (pageOf(url) !== 'inventory.html') return url;
      var m = /[?&]tab=([a-z]+)/.exec(String(url)), tab = m ? m[1] : '';
      /* tab terakhir yang diingat TIDAK dipakai lagi: Inventory kini hanya Power-up/Ore/Log (bukan view); tombol Inventory selalu membuka inventory.html */
      var pg = INV_VIEW_TABS[tab];
      return pg && !broken[pg] && canView(pg) ? pg : url;
    }

    function go(url, opts) {
      opts = opts || {};
      url = canon(url);
      /* hub Profil/Teman/Pesan/Pengaturan sudah terbuka: pindah tab DI TEMPAT (tanpa teardown, fade, atau memuat ulang view) */
      if (current && current.name === 'profile' && (pageOf(url) === 'profile.html' || HUB_TABS[pageOf(url)])) {
        var H = UT().AccountHub;
        if (H && H.handle && H.handle(url)) return Promise.resolve(true);
      }
      var id = ++navId, name = viewName(url), toView = !!name && canView(url);
      var tabKind = opts.kind === 'tab' && toView && !!current;
      var mode = hooks.leave ? hooks.leave(tabKind ? 'now' : (opts.kind || 'delay')) : '';
      pushHistory(url, opts);
      function swap() {
        teardown();
        if (!toView) { enterFrame(url); return Promise.resolve(false); }
        return enterView(name, url, id, tabKind).then(function () { return true; });
      }
      /* pindah tab: isi lama memudar sebentar (bar tab tetap), lalu halaman baru dipasang di tempat yang sama (lihat loader.enter + before) */
      if (tabKind) {
        holdTab(true);
        var rm = false; try { rm = !!(G.matchMedia && G.matchMedia('(prefers-reduced-motion: reduce)').matches); } catch (e) { /* abaikan */ }
        return new Promise(function (r) { G.setTimeout(r, rm ? 0 : 110); }).then(function () { return id === navId ? enterView(name, url, id, true).then(function () { return true; }) : false; });
      }
      /* transisi: gelapkan dulu, baru halaman lama dilepas. Navigasi yang lebih baru membatalkan yang ini. */
      if (mode !== 'delay' || !hooks.cover) return swap();
      return hooks.cover().then(function () { return id === navId ? swap() : false; });
    }

    function start(url) {
      initialUrl = url;
      try { G.history.replaceState({ spa: url }, ''); } catch (e) { /* abaikan */ }
      if (!canView(url)) return false;
      go(url, { history: 'none', kind: 'quiet' });
      return true;
    }

    function install(o) {
      frame = o.frame; view = o.view; hooks = o.hooks || {}; frameUrl = typeof o.frameUrl === 'function' ? o.frameUrl : null;
      if (PM()) PM().managed = true;
      G.addEventListener('popstate', function (e) {
        var u = e.state && e.state.spa;
        if (u) go(u, { history: 'none' });
      });
      try {
        var mq = G.matchMedia(ROTATED), onRot = function () { if (api.viewActive && current && !canView(current.url)) go(current.url, { history: 'none', kind: 'quiet' }); };
        if (mq.addEventListener) mq.addEventListener('change', onRot); else if (mq.addListener) mq.addListener(onRot);
      } catch (e) { /* abaikan */ }
    }

    /* preload(url): siapkan view di latar (idle) agar saat dibuka tinggal pasang DOM+mount. Mengembalikan Promise<boolean>. */
    var prepared = Object.create(null);
    function preload(url) {
      var name = viewName(url), pg = pageOf(url);
      if (!name || !canView(url) || prepared[pg]) return Promise.resolve(false);
      prepared[pg] = 1;
      if (!loader) loader = makeLoader(G);
      if (!loader.prepare) return Promise.resolve(false);
      return loader.prepare(pg).then(function () { return true; }, function (e) { delete prepared[pg]; warn('[Spa] preload gagal ' + pg, e); return false; });
    }

    api.mount = install;
    api.preload = preload;
    api.start = start;
    api.go = go;
    api.canView = canView;
    api.viewName = viewName;
    api.pageOf = pageOf;
    api.canon = canon;
    api.current = function () { return current ? { name: current.name, url: current.url } : null; };
    api.initialUrl = function () { return initialUrl; };
    api.settle = function (el) { return settle(el); };   /* hub Profil memakai ini untuk pane tab: gambar siap sebelum tab ditampilkan */
    api.viewList = function () { return Object.keys(VIEWS); };
    return api;
  }

  var api = create();
  api.create = create;
  api.pageOf = pageOf;
  api.viewName = viewName;
  return api;
});

