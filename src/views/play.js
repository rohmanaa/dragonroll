/* play.js — shell SPA tanpa overlay loading antar halaman.
   Pindah halaman view (SPA) instant tanpa reload dokumen. Gameplay/tambang/splash tetap lewat iframe. */
(function () {
  var NESTED = false, ROT = '(orientation:portrait) and (pointer:coarse)';
  try { NESTED = window.top !== window && /[?&]nested=1(&|$)/.test(location.search) && window.parent.__utOuterShell === true; } catch (e) {}
  if (window.top !== window && !NESTED) { try { window.top.location.replace(location.href); return; } catch (e) { } }
  if (window.top === window) window.__utOuterShell = true;
  function nestedUrl(u) { return 'play.html?nested=1&go=' + encodeURIComponent(u); }
  function frameUrl(u) { try { if (!NESTED && window.matchMedia(ROT).matches) return nestedUrl(u); } catch (e) {} return (window.UT&&UT.Pages?UT.Pages.url(u):u); }
  var f = document.getElementById('f'), go = 'splash.html';
  try {
    if (window.UT && UT.PrettyUrl && UT.PrettyUrl.shouldUsePretty()) {
      go = UT.PrettyUrl.getGoFromUrl();
    } else {
      var q = new URLSearchParams(location.search).get('go');
      if (q && /^[A-Za-z0-9_-]+\.html(\?[^#]*)?(#.*)?$/.test(q) && !/^(play|index)\.html/.test(q)) go = q;
    }
  } catch (e) {}

  /* ================= Suara & musik (dimiliki pembungkus agar tidak putus antar halaman) ================= */
  function settings() {
    try { var s = (f.contentWindow.PlayerData || window.PlayerData).settings(); return { music: s.music !== false, sound: s.sound !== false }; } catch (e) {}
    return { music: true, sound: true };
  }
  function musicVol() { try { var v = parseInt(UT.Prefs.get('musicVol', 30), 10); return (isNaN(v) ? 30 : Math.max(0, Math.min(100, v))) / 100; } catch (e) { return 0.3; } }
  function sfxVol() { try { var v = parseInt(UT.Prefs.get('sfxVol', 100), 10); return (isNaN(v) ? 100 : Math.max(0, Math.min(100, v))) / 100; } catch (e) { return 1; } }

  var TRACKS = ['assets/audio/music/sunset-plains.mp3', 'assets/audio/music/community.mp3', 'assets/audio/music/first-light-particles.mp3', 'assets/audio/music/rainy.mp3'], ti = 0, bgm = null, fadeRaf = 0;
  var wantMusic = false;
  function ensureBgm() {
    if (bgm) return bgm;
    try {
      bgm = new Audio(); bgm.preload = 'auto'; bgm.src = TRACKS[ti]; bgm.volume = 0;
      bgm.addEventListener('ended', function () { ti = (ti + 1) % TRACKS.length; bgm.src = TRACKS[ti]; syncMusic(); });
    } catch (e) { bgm = null; }
    return bgm;
  }
  function fadeTo(v, ms, done) {
    cancelAnimationFrame(fadeRaf);
    if (!bgm) { if (done) done(); return; }
    var from = bgm.volume, t0 = performance.now();
    (function step(now) {
      var k = Math.min(1, (now - t0) / ms);
      try { bgm.volume = Math.max(0, Math.min(1, from + (v - from) * k)); } catch (e) {}
      if (k < 1) fadeRaf = requestAnimationFrame(step); else if (done) done();
    })(t0);
  }
  var needGesture = false;
  function syncMusic() {
    if (NESTED) { try { window.parent.UTShell.syncMusic(); } catch (e) {} return; }
    var on = wantMusic && settings().music && !document.hidden;
    if (on) {
      if (!ensureBgm()) return;
      if (bgm.paused) {
        var p; try { p = bgm.play(); } catch (e) {}
        if (p && p.catch) p.catch(function () { needGesture = true; });
        else if (!p) needGesture = true;
      }
      fadeTo(musicVol(), 400);
    } else if (bgm && !bgm.paused) {
      fadeTo(0, 300, function () { if (!(wantMusic && settings().music && !document.hidden)) { try { bgm.pause(); } catch (e) {} } });
    }
  }
  function onGesture() { if (needGesture) { needGesture = false; syncMusic(); } }
  ['pointerup', 'touchend', 'click', 'keydown'].forEach(function (ev) { window.addEventListener(ev, onGesture, true); });
  document.addEventListener('visibilitychange', syncMusic);

  var clickPool = [], clickI = 0;
  function playClick() {
    if (NESTED) { try { window.parent.UTShell.click(); } catch (e) {} return; }
    if (!settings().sound) return;
    try {
      if (!clickPool.length) for (var i = 0; i < 4; i++) { var a = new Audio('assets/audio/sfx/ui/button-click.mp3'); a.preload = 'auto'; clickPool.push(a); }
      var el = clickPool[clickI++ % clickPool.length]; el.currentTime = 0; el.volume = sfxVol();
      var p = el.play(); if (p && p.catch) p.catch(function () {});
    } catch (e) {}
  }
  function setWant(v) { if (NESTED) { try { window.parent.UTShell.want(!!v); } catch (e) {} return; } wantMusic = !!v; syncMusic(); }
  window.UTShell = { click: playClick, syncMusic: syncMusic, want: setWant, enter: function () { setWant(true); } };

  function afterTap() { setTimeout(syncMusic, 0); setTimeout(syncMusic, 120); }

  /* ================= Prefetch halaman berikutnya (saat idle) ================= */
  var NEXT = {
    'lobby.html': ['mode.html', 'shop.html', 'karakter.html', 'profile.html', 'inventory.html'],
    'mode.html': ['gameplay.html', 'room.html', 'lobby.html'],
    'room.html': ['gameplay.html', 'mode.html'],
    'shop.html': ['lobby.html'], 'inventory.html': ['lobby.html'], 'pet.html': ['lobby.html'], 'frame.html': ['lobby.html'], 'efek.html': ['lobby.html'], 'dadu.html': ['lobby.html'], 'hadiah-misi.html': ['lobby.html'], 'mail.html': ['lobby.html'], 'settings.html': ['lobby.html'], 'karakter.html': ['lobby.html'],
    'profile.html': ['lobby.html', 'tambang.html'], 'leaderboard.html': ['lobby.html'], 'tambang.html': ['lobby.html', 'shop.html'], 'friendship.html': ['lobby.html']
  }, warmed = {};
  function warm(page) {
    if (warmed[page]) return; warmed[page] = 1;
    fetch((window.UT&&UT.Pages?UT.Pages.url(page):page)).then(function (r) { return r.ok ? r.text() : ''; }).then(function (html) {
      var re = /<(?:script[^>]+src|link[^>]+href)=["']([^"']+\.(?:js|css))["']/gi, m, n = 0;
      while ((m = re.exec(html)) && n++ < 120) { if (!/^(https?:)?\/\//i.test(m[1])) fetch(m[1]).catch(function () {}); }
    }).catch(function () {});
  }
  function prefetchNext(name) {
    try {
      var c = navigator.connection || {};
      if (c.saveData || /2g/.test(c.effectiveType || '')) return;
      var list = NEXT[name] || [];
      var run = function () {
        var tier = document.documentElement.getAttribute('data-graphics') || 'normal';
        var warmCount = tier === 'low' ? 0 : tier === 'normal' ? 1 : tier === 'high' ? 3 : 9;
        list.slice(0, warmCount).forEach(warm);
        try {
          var g = document.documentElement.getAttribute('data-graphics') || 'normal';
          var n = g === 'low' ? 0 : g === 'normal' ? 1 : g === 'high' ? 3 : 9;
          if (n && window.UT && UT.Spa && UT.Spa.preload) {
            var q = list.slice(0, n), i = 0;
            (function nxt() { if (i >= q.length) return; UT.Spa.preload(q[i++]).then(function () { setTimeout(nxt, 400); }); })();
          }
        } catch (e) {}
      };
      if (window.requestIdleCallback) requestIdleCallback(run, { timeout: 3000 }); else setTimeout(run, 1500);
    } catch (e) {}
  }

  /* ================= Pasang pada setiap halaman yang dimuat di iframe (gameplay, tambang, splash) ================= */
  var GL = window.UT && UT.GameLoading;
  /* Layar muat gameplay: tampil -> timer mulai (GL.start) -> adegan gameplay memasang kelas .gp-ready di <html>-nya (main.js)
     -> "Siap?" sebentar (GL.ready) -> layar ditutup + timer berhenti (GL.stop). GP_MAX = pengaman agar layar tidak pernah macet. */
  var GP_MAX = 25000, GP_HOLD = 700, gpPoll = 0, gpMax = 0, gpHold = 0;
  function gpClear() { clearInterval(gpPoll); clearTimeout(gpMax); clearTimeout(gpHold); gpPoll = gpMax = gpHold = 0; }
  function setGp(show) {
    var ov = document.getElementById('ov');
    if (!ov) return;
    if (show) {
      var was = !ov.hidden && ov.classList.contains('gp');
      ov.hidden = false; ov.classList.add('gp');
      if (!was) { clearTimeout(gpHold); gpHold = 0; clearTimeout(gpMax); gpMax = setTimeout(gpOpen, GP_MAX + 20000); GL && GL.start(); }   /* pengaman total bila iframe tak kunjung selesai dimuat */   /* sudah tampil (mis. dari tombol Main) = jangan reset timer */
    } else {
      gpClear(); ov.hidden = true; ov.classList.remove('gp'); GL && GL.stop();
    }
  }
  function gpOpen() {   /* adegan siap (atau pengaman habis): "Siap?" sebentar, lalu buka layar */
    if (gpHold) return;
    clearInterval(gpPoll); clearTimeout(gpMax); gpPoll = gpMax = 0;
    GL && GL.ready();
    gpHold = setTimeout(function () { gpHold = 0; setGp(false); }, GP_HOLD);
  }
  function gpWatch(w) {   /* pantau .gp-ready di dokumen gameplay (iframe) */
    clearInterval(gpPoll); clearTimeout(gpMax);
    var check = function () {
      try { if (w.document.documentElement.classList.contains('gp-ready')) gpOpen(); } catch (e) { gpOpen(); }
    };
    check();
    if (!gpHold) { gpPoll = setInterval(check, 100); gpMax = setTimeout(gpOpen, GP_MAX); }
  }
  var heavy = sessionStorage.getItem('ut:nav-heavy') === '1';
  var toGp = heavy;
  if (toGp) setGp(true);
  f.addEventListener('load', function () {
    if (window.UT && UT.Spa && UT.Spa.viewActive) return;
    var w; try { w = f.contentWindow; w.document; } catch (e) { return; }
    var name = (w.location.pathname.split('/').pop() || 'index.html');
    /* about:blank (blankFrame() milik spa-host saat masuk view) bukan halaman tujuan: abaikan total. Sebelumnya load kosong ini jatuh ke cabang
       "bukan gameplay" di bawah -> setGp(false) mematikan layar muat tepat setelah dinyalakan (gameplay tampil duluan, layar muat baru muncul
       saat gameplay selesai dimuat lalu langsung "Siap?"/hilang = tampak rusak). */
    if (name === 'blank' || String(w.location.href) === 'about:blank') return;
    /* halaman iframe selesai dimuat: buka tirai setelah font-nya siap (font-display:block -> teks tak terlihat sampai font datang), maks 1,2 dtk */
    /* Sama seperti halaman view (UT.Spa.settle): tirai baru dibuka setelah (1) modul halaman selesai merender (DOM tenang), (2) gambar <img> dan url() di CSS
       (latar, bingkai) tiba + terdekode, (3) font siap. Sebelumnya cukup event load + font, sehingga halaman iframe (Tambang, Power-up) terbuka saat
       kartu/gambar masih muncul satu per satu. Dibatasi IFR_MAX agar tidak macet bila halaman terus berubah (animasi/3D). */
    try {
      var IFR_MAX = 2000, wd = w.document;
      var quiet = new Promise(function (res) {
        var last = Date.now(), t0 = last, mo = null, iv = 0;
        try { mo = new w.MutationObserver(function () { last = Date.now(); }); mo.observe(wd.documentElement, { childList: true, subtree: true }); } catch (e) { res(); return; }
        iv = setInterval(function () { var n = Date.now(); if (n - last >= 90 || n - t0 >= 700) { clearInterval(iv); mo.disconnect(); res(); } }, 40);
      });
      var imgs = quiet.then(function () { return (UT.Spa && UT.Spa.settle) ? UT.Spa.settle(wd.body || wd.documentElement) : null; });
      var fonts = imgs.then(function () { var ff = wd.fonts; return (ff && ff.ready && ff.status === 'loading') ? ff.ready : null; });
      Promise.race([fonts, new Promise(function (r) { setTimeout(r, IFR_MAX); })]).then(reveal, reveal);
      if (!/^splash\.html$/i.test(name)) { try { UT.Native && UT.Native.hideSplash(); } catch (e) {} }   /* halaman iframe non-splash siap */
    } catch (e) { reveal(); }
    var shown = !document.hidden;
    if (name === 'gameplay.html') { setWant(false); }
    if (name === 'gameplay.html' && shown) setGp(true);
    else if (name === 'splash.html') { setWant(false); setGp(false); }
    else if (!/^(play|index)\.html$/.test(name)) { setWant(true); if (!(gpHold || gpMax || gpPoll)) setGp(false); }   /* layar muat gameplay yang masih berjalan tidak dimatikan oleh load halaman lain */
    if (name === 'gameplay.html' && shown) gpWatch(w);
    try { w.focus(); } catch (e) {}
    try { w.document.addEventListener('click', afterTap, true); } catch (e) {}
    prefetchNext(name);
    if (!NESTED && window.UT && UT.GraphicsAuto) UT.GraphicsAuto.afterReady();
  });

  /* ================= Transisi antar-halaman: gelap -> ganti halaman -> terbuka ================= */
  var tr = document.getElementById('tr'), trTimer = 0, TR_MS = 150, TR_MAX = 4000;   /* TR_MAX = pengaman agar layar tidak pernah macet gelap */
  function reveal() { clearTimeout(trTimer); trTimer = 0; if (tr) tr.classList.remove('on'); }
  function cover() {
    if (!tr) return Promise.resolve();
    clearTimeout(trTimer); tr.classList.add('on'); trTimer = setTimeout(reveal, TR_MAX);
    var rm = window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches;
    return new Promise(function (r) { setTimeout(r, rm ? 0 : TR_MS); });
  }

  /* ================= SPA: semua page (kecuali tambang, splash, gameplay) dirender di #view tanpa reload ================= */
  document.addEventListener('click', afterTap, true);
  if (!NESTED && window.UT && UT.GraphicsAuto) { try { UT.GraphicsAuto.boot(); } catch (e) {} }
  if (window.UT && UT.Spa) {
    UT.Spa.mount({
      frame: f, view: document.getElementById('view'), frameUrl: frameUrl,
      hooks: {
        leave: function (kind) {
          var heavy = sessionStorage.getItem('ut:nav-heavy') === '1';
          sessionStorage.removeItem('ut:nav-heavy');
          if (heavy) setGp(true);   if (heavy) reveal();   /* jalur SPA: layar muat tampil segera sebelum iframe gameplay dimuat */
          return (kind === 'now' || heavy) ? 'now' : 'delay';
        },
        cover: cover, reveal: reveal,
        ready: function (name) {
          try { UT.Native && UT.Native.hideSplash(); } catch (e) {}   /* view (Lobby dst.) tampil = splash native boleh ditutup */
          setGp(false);   /* halaman view aktif = sudah keluar dari gameplay */
          setWant(true);
          prefetchNext(UT.Spa.page || name + '.html');
          if (!NESTED && UT.GraphicsAuto) UT.GraphicsAuto.afterReady();
        }
      }
    });
    if (UT.Spa.start(go)) {
      /* preload semua halaman view di latar (idle) agar pindah halaman instant tanpa jeda fetch */
      var all = UT.Spa.viewList ? UT.Spa.viewList() : [];
      var todo = all.map(function (n) { return n + '.html'; }).filter(function (p) {
        return p !== go && p !== 'tambang.html' && p !== 'splash.html' && p !== 'gameplay.html';
      });
      var i = 0;
      (function nxt() {
        if (i >= todo.length) return;
        UT.Spa.preload(todo[i++]).then(function () { setTimeout(nxt, 100); }, function () { nxt(); });
      })();
      return;
    }
  }
  f.src = frameUrl(go);
})();
