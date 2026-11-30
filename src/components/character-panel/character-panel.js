/* Dragon Roll — src/components/character-panel/character-panel.js (komponen Panel Karakter reusable; skrip klasik)
   Urutan muat: ui-core.js -> character-panel.js. Mendaftar ke UT.Hud; character-panel.css dimuat otomatis dari folder yang sama.
   Komponen hanya MENGGAMBAR panel (panggung + tombol gender + wadah tampilan). Renderer 3D/canvas tetap milik halaman.
   var p = UT.Hud.create('character-panel', { gender:'m', genderToggle:true, onGender:function(g){}, ids:{ m:'g1', f:'g2', view:'show' }, canvasId:'gl' });
   parent.appendChild(p.el);   p.view -> wadah tampilan;  p.setGender('f');  p.get() -> 'm'|'f'
   Deklaratif: <div class="ut-cpanel" data-cpanel> ... </div> sudah cukup bila markup ditulis sendiri (CSS saja); hydrate() hanya
   memasang perilaku gender pada tombol .ut-cpanel-gd di dalamnya (data-g="m|f", atau urutan pertama = m, kedua = f). */
(function (win, doc) {
  'use strict';
  var UT = win.UT;
  if (!UT || !UT.Hud || typeof UT.Hud.register !== 'function') { if (win.console) win.console.error('[UT.Hud] character-panel.js: muat ui-core.js lebih dulu.'); return; }
  if (UT.Hud.has('character-panel')) return;
  var CSS_ID = 'ut-cpanel-css';
  (function (s) {
    if (doc.getElementById(CSS_ID) || !s || !s.src) return;
    var href = s.src.replace(/character-panel\.js(\?.*)?$/, 'character-panel.css'); if (href === s.src) return;
    var l = doc.createElement('link'); l.rel = 'stylesheet'; l.id = CSS_ID; l.href = href; (doc.head || doc.documentElement).appendChild(l);
  })(doc.currentScript);

  function wire(el, o) {
    o = o || {};
    var btns = [].slice.call(el.querySelectorAll('.ut-cpanel-gd')), cur = o.gender || null;
    function key(b, i) { return b.getAttribute('data-g') || (i === 0 ? 'm' : 'f'); }
    function paint() { btns.forEach(function (b, i) { var on = key(b, i) === cur; b.classList.toggle('on', on); b.setAttribute('aria-pressed', on ? 'true' : 'false'); }); }
    btns.forEach(function (b, i) {
      b.addEventListener('click', function () { cur = key(b, i); paint(); if (typeof o.onGender === 'function') o.onGender(cur); });
    });
    paint();
    return { setGender: function (g) { cur = g; paint(); }, get: function () { return cur; } };
  }

  function create(o) {
    o = o || {}; var ids = o.ids || {};
    var el = doc.createElement('div'); el.className = 'ut-cpanel' + (o.className ? ' ' + o.className : ''); el.setAttribute('data-cpanel', '');
    if (o.genderToggle !== false) {
      var row = doc.createElement('div'); row.className = 'ut-cpanel-gds';
      [['m', '♂', 'Laki-laki'], ['f', '♀', 'Perempuan']].forEach(function (g) {
        var b = doc.createElement('button'); b.type = 'button'; b.className = 'ut-cpanel-gd'; b.setAttribute('data-g', g[0]);
        b.setAttribute('aria-label', g[2]); b.textContent = g[1]; if (ids[g[0]]) b.id = ids[g[0]]; row.appendChild(b);
      });
      el.appendChild(row);
    }
    var view = doc.createElement('div'); view.className = 'ut-cpanel-view'; if (ids.view) view.id = ids.view;
    if (o.canvasId) { var cv = doc.createElement('canvas'); cv.id = o.canvasId; view.appendChild(cv); }
    el.appendChild(view);
    var api = wire(el, o);
    return { el: el, view: view, setGender: api.setGender, get: api.get };
  }

  function hydrate(root) {
    [].forEach.call((root || doc).querySelectorAll('[data-cpanel]:not([data-cp-ready])'), function (el) {
      el.setAttribute('data-cp-ready', '1'); el.classList.add('ut-cpanel');
      /* tombol di dalam hanya diberi kelas/atribut; klik gender tetap ditangani halaman (mis. karakter.js) */
    });
  }
  UT.Hud.register('character-panel', { create: create, hydrate: hydrate, wire: wire });
  if (doc.readyState === 'loading') doc.addEventListener('DOMContentLoaded', function () { hydrate(doc); }); else hydrate(doc);
})(window, document);
