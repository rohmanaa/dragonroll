/* status-bar.js — isi kartu status (lihat status-bar.css). Klasik (tanpa module). Sumber data: PlayerData (coins/gems/levelInfo/walletReady) + UT.HeartsService.
   Pakai:  var sc = UT.StatusBar.mount(document.getElementById('statbar'));  ...  sc.destroy();   (mount mengembalikan {destroy, refresh}) */
(function (win, doc) {
  'use strict';
  var UT = win.UT = win.UT || {};
  if (UT.StatusBar) return;
  var IC = 'assets/images/ui/', CHICK = IC + 'white-glyphs/paha-ayam.webp';
  var fmt = function (n) { return Number(n).toLocaleString('id-ID'); };
  var SHIELD = '<svg viewBox="0 0 64 74" aria-hidden="true"><defs><linearGradient id="scg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7cc4ff"/><stop offset="1" stop-color="#2a63d6"/></linearGradient></defs><path d="M32 3 L59 12 V37 C59 55 46 67 32 72 C18 67 5 55 5 37 V12 Z" fill="url(#scg)" stroke="#ffd45a" stroke-width="4" stroke-linejoin="round"/><path d="M32 10 L53 17 V37 C53 51 43 60 32 65 C21 60 11 51 11 37 V17 Z" fill="none" stroke="rgba(255,255,255,.35)" stroke-width="2"/></svg>';
  function mmss(s) { s = Math.max(0, s | 0); return String(Math.floor(s / 60)).padStart(2, '0') + ':' + String(s % 60).padStart(2, '0'); }
  function mount(host) {
    if (!host) return { destroy: function () {}, refresh: function () {} };
    if (host._sb) return host._sb;
    host.classList.add('ut-statbar');
    var stage = host.closest('#stage') || host.parentNode; if (stage && stage.classList) stage.classList.add('has-sb');
    host.innerHTML = '<div class="sc-hrt" role="status" aria-label="Nyawa" hidden></div>'
      + '<div class="sc-res" data-k="coin" aria-label="Coin"><img src="' + IC + 'hud/ikon-koin-emas.webp" alt="" draggable="false"><b>—</b></div>'
      + '<div class="sc-res" data-k="gem" aria-label="Emerald"><img src="' + IC + 'gem-medal-icons/berlian-hijau.webp" alt="" draggable="false"><b>—</b></div>'
      + '<div class="sc-lv" aria-label="Level"><div class="sc-sh">' + SHIELD + '<b class="t-title">1</b></div><div class="sc-bar" role="progressbar" aria-label="Progres level" aria-valuemin="0" aria-valuemax="100" aria-valuenow="0"><i></i><em></em></div></div>';
    var q = function (s) { return host.querySelector(s); }, PD = win.PlayerData, off = [], key = '';
    /* klik Coin/Emerald diteruskan ke tombol lama halaman (#cur-co / #cur-em) bila ada: perilakunya (buka Toko/Tambang/tab) tidak berubah */
    var ORIG = { coin: '#cur-co', gem: '#cur-em' };
    function onClick(e) {
      var hh = e.target.closest && e.target.closest('.sc-hrt');
      if (hh && UT.HeartsGate && UT.HeartsGate.showShop) { UT.HeartsGate.showShop(); return; }
      var r = e.target.closest && e.target.closest('.sc-res'); if (!r) return;
      var o = doc.querySelector(ORIG[r.dataset.k]); if (o) o.click();
    }
    host.addEventListener('click', onClick);
    [].forEach.call(host.querySelectorAll('.sc-res'), function (r) { if (doc.querySelector(ORIG[r.dataset.k] + '[role="button"],' + ORIG[r.dataset.k] + '[data-act]')) { r.setAttribute('data-go', '1'); r.setAttribute('role', 'button'); r.tabIndex = 0; } });
    host.addEventListener('keydown', function (e) { if ((e.key === 'Enter' || e.key === ' ') && e.target.matches && e.target.matches('.sc-res[data-go]')) { e.preventDefault(); onClick(e); } });
    var hrt = q('.sc-hrt'), co = q('[data-k=coin] b'), em = q('[data-k=gem] b'), lvn = q('.sc-sh b'), bar = q('.sc-bar'), fill = q('.sc-bar i'), txt = q('.sc-bar em');
    function paintRes() {
      var ok = PD && PD.walletReady && PD.walletReady();
      co.textContent = ok ? fmt(PD.coins()) : '—'; em.textContent = ok ? fmt(PD.gems()) : '—';
      if (!PD || !PD.levelInfo) return;
      var i = PD.levelInfo(), pct = Math.max(0, Math.min(100, i.xpMax ? i.xpIn / i.xpMax * 100 : 0));
      lvn.textContent = i.level; lvn.classList.toggle('w3', String(i.level).length >= 3);
      fill.style.width = pct + '%'; bar.setAttribute('aria-valuenow', Math.round(pct)); txt.textContent = fmt(i.xpIn) + ' / ' + fmt(i.xpMax);
    }
    var H = UT.HeartsService && UT.HeartsService.get && UT.HeartsService.get();
    function paintHrt() {
      if (!H || !H.enabled()) { hrt.hidden = true; key = ''; return; }
      var s = H.snapshot(), n = s.hearts | 0, max = (s.max | 0) || 5, tm = (n >= max || !s.nextInSecs) ? '' : mmss(s.nextInSecs), k = n + '/' + max + '/' + tm;
      if (k === key && !hrt.hidden) return; key = k; hrt.hidden = false;
      var h = ''; for (var x = 0; x < max; x++) h += '<img src="' + CHICK + '" alt="" draggable="false"' + (x < Math.min(n, max) ? '' : ' class="e"') + '>';
      hrt.innerHTML = h + (n > max ? '<b>+' + (n - max) + '</b>' : '') + (tm ? '<span>' + tm + '</span>' : '');
      hrt.setAttribute('aria-label', 'Nyawa ' + n + ' dari ' + max + (tm ? ', berikutnya ' + tm : ''));
    }
    function refresh() { paintRes(); paintHrt(); }
    refresh();
    try { if (UT.Events && UT.Events.on) { off.push(UT.Events.on('currencyChanged', refresh)); } } catch (e) {}
    try { if (PD && PD.subscribe) { var u = PD.subscribe(refresh); if (typeof u === 'function') off.push(u); } } catch (e) {}
    try { if (H && H.onChange) { var u2 = H.onChange(paintHrt); if (typeof u2 === 'function') off.push(u2); if (H.enabled()) H.get(); } } catch (e) {}
    var iv = win.setInterval(paintHrt, 1000);
    var api = { refresh: refresh, destroy: function () { win.clearInterval(iv); off.forEach(function (f) { try { f(); } catch (e) {} }); host.removeEventListener('click', onClick); host.innerHTML = ''; host._sb = null; if (stage && stage.classList) stage.classList.remove('has-sb'); } };
    host._sb = api; return api;
  }
  UT.StatusBar = { mount: mount };
})(window, document);
