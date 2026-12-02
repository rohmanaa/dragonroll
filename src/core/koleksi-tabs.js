/* koleksi-tabs.js — satu halaman "Koleksi": tab Pet · Dadu · Frame · Aura (pola sama dengan hub Profil). Tiap tab tetap view sendiri;
   pindah tab memudar halus (kind 'tab': isi memudar, bar tetap; tanpa tirai, tanpa menambah riwayat). Dipanggil dari modul halaman: UT.KoleksiTabs.mount(env, 'pet'). */
(function (root) {
  'use strict';
  var TABS = [
    { k: 'pet', page: 'pet.html', label: 'Pet', icon: 'lobby/pet.webp' },
    { k: 'dadu', page: 'dadu.html', label: 'Dadu', icon: 'feature-icons/dadu.webp' },
    { k: 'frame', page: 'frame.html', label: 'Frame', icon: 'feature-icons/frame.webp' },
    { k: 'aura', page: 'efek.html', label: 'Aura', icon: 'gem-medal-icons/kristal-api.webp' }
  ];
  /* Satu bar dipakai ulang antar tab: saat pindah tab, UT.Spa (kind 'tab') membawa #ktabs lama ke #stage baru; mount() memakainya lagi dan
     hanya memperbarui tab aktif, jadi bar tidak dibongkar-pasang (tanpa kedip). */
  var state = { active: null };
  function mount(env, active) {
    var D = root.document, stage = D && D.querySelector('#stage');
    if (!stage) return null;
    state.active = active;
    var bar = stage.querySelector('#ktabs'), fresh = !bar;
    if (fresh) {
      bar = D.createElement('nav');
      bar.id = 'ktabs'; bar.className = 'ut-tabs'; bar.setAttribute('aria-label', 'Koleksi');
      bar.innerHTML = TABS.map(function (t) {
        return '<button class="ut-tab" type="button" data-k="' + t.k + '"><img class="ic" src="assets/images/ui/' + t.icon + '" alt=""><span>' + t.label + '</span></button>';
      }).join('');
      stage.appendChild(bar);
    }
    Array.prototype.forEach.call(bar.querySelectorAll('.ut-tab'), function (b) {
      var on = b.getAttribute('data-k') === active;
      b.classList.toggle('on', on);
      if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
    });
    if (!bar._ktBound) {
      bar._ktBound = true;
      bar.addEventListener('click', function (e) {
        var b = e.target.closest('.ut-tab');
        if (!b || b.getAttribute('data-k') === state.active) return;
        var t = TABS.filter(function (x) { return x.k === b.getAttribute('data-k'); })[0], UT = root.UT || {};
        try { if (root.PlayerData && root.PlayerData.settings().sound) UT.Audio.play('button'); } catch (x) {}
        /* umpan balik instan: tab yang diketuk langsung tampil aktif; isi halaman memudar (kind 'tab'), bar tab tidak berkedip */
        Array.prototype.forEach.call(bar.querySelectorAll('.ut-tab'), function (x) { x.classList.toggle('on', x === b); });
        if (UT.Spa && UT.Spa.go) { UT.Spa.go(t.page, { kind: 'tab', replace: true }); return; }
        root.location.replace(UT.Pages ? UT.Pages.url(t.page) : t.page);
      });
    }
    if (env && env.own) env.own(function () { if (bar.parentNode) bar.parentNode.removeChild(bar); });
    return bar;
  }
  root.UT = root.UT || {};
  root.UT.KoleksiTabs = { TABS: TABS, mount: mount };
})(window);
