/* lobby-world.js — sprinkle (bintang + titik cahaya) yang naik dari titik sentuh saat objek dunia / tombol MULAI ditap.
   Skrip klasik: UT.LobbyWorld.mount(env). Kotak objek, label, dan lencana = markup statis di pages/lobby.html (#objs);
   navigasi tetap lewat data-act di data/lobby/js/lobby.js. Partikel dibuat di #objs dan menghapus dirinya sendiri setelah animasi. */
(function (root) {
  'use strict';
  var UT = root.UT = root.UT || {};
  var D = root.document;
  var COLS = ['#ffffff', '#fff2a8', '#ffe066', '#b8f5ff', '#ffd1ec'];
  function mount(env) {
    var stage = D.getElementById('stage'), host = D.getElementById('objs'), go = D.getElementById('go');
    if (!stage || !host) return null;
    function burst(x, y, locked) {
      if (root.matchMedia && root.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      var n = locked ? 6 : 18;
      for (var i = 0; i < n; i++) {
        var p = D.createElement('i'), star = i % 3 !== 0, s = star ? 14 + Math.random() * 20 : 7 + Math.random() * 7;
        p.className = 'bst ' + (star ? 'star' : 'dot');
        p.style.cssText = 'left:' + (x + (Math.random() - .5) * 50) + 'px;top:' + (y + (Math.random() - .5) * 30) + 'px;--s:' + s.toFixed(0) + 'px;--c:' + (locked ? '#cfd6ea' : COLS[(Math.random() * COLS.length) | 0]) +
          ';--dx:' + ((Math.random() - .5) * 170).toFixed(0) + 'px;--dy:' + (-(90 + Math.random() * 190)).toFixed(0) + 'px;--r:' + ((Math.random() - .5) * 240).toFixed(0) +
          'deg;--t:' + (.9 + Math.random() * .7).toFixed(2) + 's;--dl:' + (Math.random() * .14).toFixed(2) + 's';
        p.addEventListener('animationend', function () { if (this.parentNode) this.parentNode.removeChild(this); });
        host.appendChild(p);
      }
    }
    function tapAt(e, el) {
      var r = stage.getBoundingClientRect(), k = r.width / 1920 || 1, x, y;
      if (e.clientX || e.clientY) { x = (e.clientX - r.left) / k; y = (e.clientY - r.top) / k; }
      else { var q = el.getBoundingClientRect(); x = (q.left + q.width / 2 - r.left) / k; y = (q.top + q.height / 2 - r.top) / k; }
      burst(x, y, el.classList.contains('locked'));
    }
    env.on(host, 'click', function (e) { var b = e.target.closest('.obj'); if (b) tapAt(e, b); });
    if (go) env.on(go, 'click', function (e) { tapAt(e, go); });
    return { burst: burst };
  }
  UT.LobbyWorld = { mount: mount };
})(window);
