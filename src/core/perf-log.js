/* Pencatat log performa OPSIONAL, aktif di SEMUA halaman (juga halaman yang dimuat di iframe). Tidak aktif untuk pemain biasa.
   Nyalakan: buka play.html?perf=1 sekali (tersimpan di localStorage 'ut:perf'); matikan: ?perf=0.
   Lihat: Console (filter "UT-PERF") + tab Network. Log halaman iframe diteruskan ke jendela induk, jadi cukup baca console "top".
   API: UTPerf.dump() (teks lengkap), UTPerf.copy(), UTPerf.summary() (tabel resource), UTPerf.clear().
   Isi: info perangkat, waktu muat (TTFB/DCL/load/FCP/LCP), layout shift, tugas panjang + long-animation-frame (skrip penyebab),
   resource lambat/besar (+cache), CSS/JS yang disisipkan, kapan #stage diskalakan, WebGL context, FPS setelah muat/pindah halaman, error. */
(function (G) {
  'use strict';
  var D = G.document, P = G.performance;
  if (G.__utPerfLog) return; G.__utPerfLog = 1;
  var isTop = true; try { isTop = G.top === G; } catch (e) { isTop = true; }
  var page = ((G.location.pathname || '').split('/').pop() || 'play.html') + (isTop ? '' : ' [iframe]');
  var top = null; try { if (!isTop && G.top.UTPerf && G.top.UTPerf.ingest) top = G.top.UTPerf; } catch (e) { top = null; }
  var lines = [], KEY = 'ut:perf-log', MAXL = 600, saveT = 0;
  function ms() { return Math.round(P.now()); }
  function kb(n) { return n >= 0 ? (n / 1024).toFixed(n < 10240 ? 1 : 0) + 'KB' : '?'; }
  function short(u) { try { var x = new URL(u, G.location.href); return (x.origin === G.location.origin ? x.pathname : x.host + x.pathname).replace(/^\//, '').slice(-70); } catch (e) { return String(u).slice(-70); } }
  function save() {
    if (saveT) return; saveT = G.setTimeout(function () { saveT = 0; try { G.localStorage.setItem(KEY, lines.slice(-MAXL).join('\n')); } catch (e) { /* penuh */ } }, 1200);
  }
  function out(line, sev) {
    lines.push(line); if (lines.length > MAXL * 2) lines.splice(0, MAXL);
    var f = sev === 'bad' ? 'color:#f66;font-weight:bold' : sev === 'warn' ? 'color:#fc3' : 'color:#7d7';
    try { G.console.log('%c[UT-PERF]%c ' + line, f, 'color:inherit'); } catch (e) { /* abaikan */ }
    save();
  }
  function log(tag, msg, sev) {
    var line = '+' + ms() + 'ms [' + page + '] ' + tag + ' ' + msg;
    if (top) top.ingest(line, sev); else out(line, sev);
  }
  var api = {
    lines: lines,
    ingest: function (line, sev) { out(line, sev); },
    dump: function () { return lines.join('\n'); },
    copy: function () { var t = api.dump(); try { G.navigator.clipboard.writeText(t); log('copy', 'tersalin ' + t.length + ' huruf'); } catch (e) { G.console.log(t); } return t.length; },
    clear: function () { lines.length = 0; try { G.localStorage.removeItem(KEY); } catch (e) { /* abaikan */ } },
    summary: function (since) { summary(since || 0); }
  };
  if (isTop) {
    try { var old = G.localStorage.getItem(KEY); if (old) { lines.push.apply(lines, old.split('\n').slice(-200)); lines.push('--- sesi baru ---'); } } catch (e) { /* abaikan */ }
    G.UTPerf = api;
  } else if (!top) G.UTPerf = api;

  /* ---------- info perangkat ---------- */
  (function () {
    var N = G.navigator, c = N.connection || {}, gfx = '?';
    try { gfx = (G.UT && UT.Prefs && UT.Prefs.get && UT.Prefs.get('gfx', '?')) || '?'; } catch (e) { /* abaikan */ }
    log('device', 'core ' + (N.hardwareConcurrency || '?') + ' | RAM ' + (N.deviceMemory || '?') + 'GB | layar ' + G.innerWidth + 'x' + G.innerHeight + '@' + G.devicePixelRatio +
      ' | net ' + (c.effectiveType || '?') + ' ' + (c.downlink || '?') + 'Mbps rtt ' + (c.rtt || '?') + (c.saveData ? ' SAVEDATA' : '') +
      ' | SW ' + (N.serviceWorker && N.serviceWorker.controller ? 'aktif' : 'belum') + ' | grafik ' + gfx + ' | ' + (/Mobile/.test(N.userAgent) ? 'mobile' : 'desktop'));
    log('url', G.location.href.replace(G.location.origin, ''));
  })();

  /* ---------- observer ---------- */
  function obs(type, cb, opt) { try { var o = new G.PerformanceObserver(function (l) { l.getEntries().forEach(cb); }); o.observe(Object.assign({ type: type, buffered: true }, opt || {})); return o; } catch (e) { return null; } }
  obs('paint', function (e) { log('paint', e.name + ' ' + Math.round(e.startTime) + 'ms'); });
  obs('largest-contentful-paint', function (e) { log('LCP', Math.round(e.startTime) + 'ms ' + (e.url ? short(e.url) : (e.element && e.element.tagName) || ''), e.startTime > 2500 ? 'warn' : ''); });
  var cls = 0;
  obs('layout-shift', function (e) { if (e.hadRecentInput || e.value < 0.002) return; cls += e.value; log('layout-shift', e.value.toFixed(3) + ' (total ' + cls.toFixed(3) + ')' + (e.value > 0.1 ? ' BESAR' : ''), e.value > 0.1 ? 'warn' : ''); });
  if (isTop) obs('longtask', function (e) { log('longtask', Math.round(e.duration) + 'ms mulai ' + Math.round(e.startTime), e.duration > 200 ? 'bad' : 'warn'); }, { buffered: false });
  if (isTop) obs('long-animation-frame', function (e) {
    var sc = (e.scripts || []).slice().sort(function (a, b) { return b.duration - a.duration; }).slice(0, 3).map(function (s) {
      return Math.round(s.duration) + 'ms ' + (s.invoker || s.type || '') + ' ' + short(s.sourceURL || '') + (s.sourceFunctionName ? ' ' + s.sourceFunctionName + '()' : '');
    }).join(' ; ');
    log('LoAF', Math.round(e.duration) + 'ms (render ' + Math.round(e.renderStart ? e.startTime + e.duration - e.renderStart : 0) + 'ms, blok ' + Math.round(e.blockingDuration || 0) + 'ms) ' + sc, e.duration > 150 ? 'bad' : 'warn');
  }, { buffered: false });
  obs('resource', function (e) {
    var d = Math.round(e.duration), sz = e.transferSize, cached = sz === 0 && e.decodedBodySize > 0;
    if (d > 1200 || e.decodedBodySize > 300 * 1024) log('resource', short(e.name) + ' ' + e.initiatorType + ' ' + d + 'ms ' + kb(e.decodedBodySize) + (cached ? ' (cache)' : '') + (e.renderBlockingStatus === 'blocking' ? ' RENDER-BLOCKING' : ''), d > 2500 ? 'bad' : 'warn');
  }, { buffered: true });

  /* ---------- sisipan skrip/CSS, #stage, WebGL ---------- */
  var burst = { n: 0, skipped: 0, t: 0, timer: 0 };
  function inject(tag, msg) {      /* batasi banjir baris (puluhan manifest sekaligus): 8 pertama dicatat, sisanya diringkas */
    var now = P.now(); if (now - burst.t > 300) { burst.n = 0; } burst.t = now;
    if (++burst.n <= 8) { log(tag, msg); return; }
    burst.skipped++; G.clearTimeout(burst.timer);
    burst.timer = G.setTimeout(function () { log('+file', '... dan ' + burst.skipped + ' skrip/css lagi dimuat berurutan'); burst.skipped = 0; }, 350);
  }
  try {
    var seenStage = false;
    new G.MutationObserver(function (list) {
      list.forEach(function (m) {
        m.addedNodes.forEach(function (n) {
          if (n.nodeType !== 1) return;
          var t = n.tagName;
          if (t === 'SCRIPT' && n.src) inject('+script', short(n.src) + (n.async ? '' : ' (sync)') + (n.type === 'module' ? ' module' : ''));
          else if (t === 'LINK' && n.rel === 'stylesheet') inject('+css', short(n.href));
          else if (t === 'STYLE') log('+style', (n.id || 'inline') + ' ' + (n.textContent || '').length + ' huruf');
          if (!seenStage && (n.id === 'stage' || (n.querySelector && n.querySelector('#stage')))) {
            seenStage = true; var st = D.getElementById('stage'); if (!st) return;
            log('stage', 'ada di DOM');
            new G.MutationObserver(function (_, o) { if (st.style.transform) { log('stage-fit', 'skala diterapkan ' + st.style.transform.slice(0, 30)); o.disconnect(); } }).observe(st, { attributes: true, attributeFilter: ['style'] });
          }
        });
      });
    }).observe(D, { childList: true, subtree: true });
  } catch (e) { /* abaikan */ }
  try {
    var proto = G.HTMLCanvasElement && G.HTMLCanvasElement.prototype, gc = proto.getContext, nGl = 0;
    proto.getContext = function (type) {
      var r = gc.apply(this, arguments);
      if (/webgl/i.test(String(type))) { nGl++; log('webgl', 'context #' + nGl + ' ' + this.width + 'x' + this.height + (r ? '' : ' GAGAL'), nGl > 2 ? 'warn' : ''); }
      return r;
    };
  } catch (e) { /* abaikan */ }

  /* ---------- siklus muat ---------- */
  D.addEventListener('readystatechange', function () { log('readyState', D.readyState); });
  D.addEventListener('DOMContentLoaded', function () { log('DOMContentLoaded', ''); });
  if (D.fonts && D.fonts.ready) D.fonts.ready.then(function () { log('fonts', 'siap'); });
  function mem() { var m = P.memory; return m ? ' | heap ' + Math.round(m.usedJSHeapSize / 1048576) + 'MB' : ''; }

  function fps(label, dur) {
    var n = 0, t0 = P.now(), last = t0, worst = 0, slow = 0;
    (function f(now) {
      n++; var g = now - last; last = now; if (n > 1) { worst = Math.max(worst, g); if (g > 50) slow++; }
      if (now - t0 < dur) G.requestAnimationFrame(f);
      else { var fp = Math.round(n / ((now - t0) / 1000)); log('fps', label + ' ' + fp + 'fps, frame terburuk ' + Math.round(worst) + 'ms, frame >50ms: ' + slow + mem(), fp < 30 ? 'bad' : fp < 50 ? 'warn' : ''); }
    })(t0);
  }
  function summary(since) {
    var rs = P.getEntriesByType('resource').filter(function (e) { return e.startTime >= since; });
    if (!rs.length) return;
    var by = {}, tot = 0, hit = 0;
    rs.forEach(function (e) { var k = e.initiatorType || '?'; var b = by[k] = by[k] || { n: 0, kb: 0, ms: 0 }; b.n++; b.kb += (e.transferSize || 0) / 1024; b.ms += e.duration; tot += e.transferSize || 0; if (e.transferSize === 0 && e.decodedBodySize > 0) hit++; });
    log('net-total', rs.length + ' file, ' + kb(tot) + ' via jaringan, ' + hit + ' dari cache | ' + Object.keys(by).map(function (k) { return k + ':' + by[k].n + '/' + Math.round(by[k].kb) + 'KB'; }).join(' '));
    rs.slice().sort(function (a, b) { return b.duration - a.duration; }).slice(0, 8).forEach(function (e, i) {
      log('net-lambat#' + (i + 1), short(e.name) + ' ' + e.initiatorType + ' ' + Math.round(e.duration) + 'ms (mulai ' + Math.round(e.startTime) + ', tunggu ' + Math.round(e.responseStart - e.requestStart) + 'ms) ' + kb(e.decodedBodySize) + (e.transferSize === 0 ? ' cache' : ''));
    });
    rs.slice().sort(function (a, b) { return b.decodedBodySize - a.decodedBodySize; }).slice(0, 6).forEach(function (e, i) {
      log('net-besar#' + (i + 1), short(e.name) + ' ' + kb(e.decodedBodySize) + ' (jaringan ' + kb(e.transferSize) + ') ' + Math.round(e.duration) + 'ms');
    });
    try { G.console.table(rs.slice().sort(function (a, b) { return b.duration - a.duration; }).slice(0, 15).map(function (e) { return { file: short(e.name), tipe: e.initiatorType, ms: Math.round(e.duration), kb: Math.round(e.decodedBodySize / 1024), cache: e.transferSize === 0 }; })); } catch (e) { /* abaikan */ }
  }
  function onLoad() {
    var n = P.getEntriesByType('navigation')[0];
    if (n) log('navigasi', 'TTFB ' + Math.round(n.responseStart) + ' | DOM interaktif ' + Math.round(n.domInteractive) + ' | DCL ' + Math.round(n.domContentLoadedEventEnd) + ' | load ' + Math.round(n.loadEventStart) + 'ms' + mem(), n.loadEventStart > 3000 ? 'warn' : '');
    G.setTimeout(function () { summary(0); fps('setelah muat', 3000); }, 2500);
  }
  if (D.readyState === 'complete') onLoad(); else G.addEventListener('load', onLoad);

  G.addEventListener('error', function (e) { log('ERROR', (e.message || 'error') + ' @ ' + short(e.filename || '') + ':' + (e.lineno || ''), 'bad'); });
  G.addEventListener('unhandledrejection', function (e) { log('REJECT', String((e.reason && (e.reason.stack || e.reason.message)) || e.reason).slice(0, 220), 'bad'); });

  /* ---------- perpindahan halaman SPA (hanya di jendela induk) ---------- */
  function hookSpa() {
    var S = G.UT && G.UT.Spa; if (!S || !S.go || S.__perfHook) return !!(S && S.__perfHook); S.__perfHook = 1;
    var go = S.go;
    S.go = function (pg, o) {
      var t0 = P.now(), V = D.getElementById('view'), done = 0;
      log('NAV', '>> ' + pg + (o && o.kind ? ' (' + o.kind + ')' : ''));
      (function w() {
        var now = P.now(), fr = D.getElementById('f');
        var shown = (V && !V.hidden && !V.classList.contains('pending')) || (fr && !fr.classList.contains('off') && now - t0 > 250);
        if (shown && now - t0 > 30 && !done) { done = 1; log('NAV', pg + ' tampil setelah ' + Math.round(now - t0) + 'ms', now - t0 > 1500 ? 'bad' : now - t0 > 700 ? 'warn' : ''); G.setTimeout(function () { summary(t0); fps(pg, 2000); }, 2200); return; }
        if (now - t0 < 15000) G.requestAnimationFrame(w); else log('NAV', pg + ' TIDAK tampil dalam 15 dtk', 'bad');
      })();
      return go.apply(this, arguments);
    };
    return true;
  }
  if (isTop) { var tries = 0, iv = G.setInterval(function () { if (hookSpa() || ++tries > 100) G.clearInterval(iv); }, 100); }
})(window);
