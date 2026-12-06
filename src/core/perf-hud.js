/* Panel diagnostik OPSIONAL: buka play.html?perf=1 (tidak aktif untuk pemain biasa). Mengukur di perangkat sendiri: per perpindahan halaman
   waktu ketuk->tampil, total tugas panjang (main thread macet), jeda frame terburuk, FPS 2 dtk sesudah tampil; plus info perangkat/GPU/tingkat grafik.
   Tombol "Salin" menaruh ringkasannya di clipboard supaya bisa dikirim. */
(function (G) {
  'use strict';
  var D = G.document, rows = [], long = 0, fps = 0, box, list, info;
  function gpu() {
    try { var c = D.createElement('canvas'), g = c.getContext('webgl'), e = g && g.getExtension('WEBGL_debug_renderer_info'); return e ? g.getParameter(e.UNMASKED_RENDERER_WEBGL) : (g ? 'webgl' : 'tanpa webgl'); } catch (e) { return '?'; }
  }
  function tier() { try { var A = G.UT && UT.GraphicsAuto; return (A && A.tier && A.tier()) || (UT.Prefs && UT.Prefs.get('gfx', '?')) || '?'; } catch (e) { return '?'; } }
  function text() {
    return info + '\n' + rows.map(function (r) { return r.page + ': tampil ' + r.show + 'ms, macet ' + r.long + 'ms, frame terburuk ' + r.gap + 'ms, fps ' + r.fps; }).join('\n');
  }
  function paint() { if (list) list.textContent = rows.slice(-8).map(function (r) { return r.page + ' ' + r.show + 'ms | macet ' + r.long + ' | gap ' + r.gap + ' | ' + r.fps + 'fps'; }).join('\n'); }
  function build() {
    box = D.createElement('div');
    box.style.cssText = 'position:fixed;left:4px;bottom:4px;z-index:2147483647;background:rgba(0,0,0,.78);color:#9f9;font:11px/1.35 monospace;padding:6px 8px;border-radius:6px;max-width:92vw;white-space:pre-wrap';
    info = 'perf | core ' + (G.navigator.hardwareConcurrency || '?') + ' | RAM ' + (G.navigator.deviceMemory || '?') + 'GB | grafik ' + tier() + ' | ' + gpu() + ' | ' + G.innerWidth + 'x' + G.innerHeight + '@' + G.devicePixelRatio;
    var h = D.createElement('div'); h.textContent = info; box.appendChild(h);
    list = D.createElement('div'); box.appendChild(list);
    var b = D.createElement('button'); b.textContent = 'Salin'; b.style.cssText = 'margin-top:4px;font:inherit';
    b.onclick = function () { try { G.navigator.clipboard.writeText(G.UTPerf ? G.UTPerf.dump() + '\n\n' + text() : text()); b.textContent = 'Tersalin'; } catch (e) { b.textContent = 'Gagal'; } };
    box.appendChild(b); D.body.appendChild(box);
  }
  function measure(page) {
    var V = D.getElementById('view'), t0 = G.performance.now(), l0 = long, last = t0, gap = 0, shown = 0, frames = 0, tEnd = 0;
    (function f() {
      var now = G.performance.now(); gap = Math.max(gap, now - last); last = now;
      var ok = (V && !V.hidden && !V.classList.contains('pending')) || (D.getElementById('f') && !D.getElementById('f').classList.contains('off') && now - t0 > 200);
      if (ok && !shown && now - t0 > 30) { shown = now - t0; tEnd = now + 2000; gap = 0; frames = 0; l0 = long; }
      if (shown) frames++;
      if (now - t0 > 15000 || (shown && now > tEnd)) {
        rows.push({ page: page, show: Math.round(shown), long: Math.round(long - l0), gap: Math.round(gap), fps: Math.round(frames / 2) }); paint(); return;
      }
      G.requestAnimationFrame(f);
    })();
  }
  function start() {
    try { new G.PerformanceObserver(function (l) { l.getEntries().forEach(function (e) { long += e.duration; }); }).observe({ type: 'longtask' }); } catch (e) { /* abaikan */ }
    build();
    var S = G.UT && UT.Spa; if (!S || !S.go) return;
    var go = S.go; S.go = function (page) { measure(String(page)); return go.apply(this, arguments); };
  }
  if (D.readyState === 'complete') G.setTimeout(start, 500); else G.addEventListener('load', function () { G.setTimeout(start, 500); });
})(window);
