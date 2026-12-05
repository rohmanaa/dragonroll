/* Hearts gate — lapisan UI tipis di atas UT.HeartsService (src/services/hearts-service.js), khusus browser.
   Dipakai SEMUA jalur yang memulai match: RoomFlow.launch (Quick Start / VS Computer / Create Room / Online),
   serta "Mulai ulang" & "Main lagi" di gameplay. Satu pintu = aturan hati tidak bisa terlewat di salah satu jalur.

     UT.HeartsGate.spend()   -> Promise<boolean>  potong 1 hati di server; false + modal "Hati habis" bila habis.
     UT.HeartsGate.guard()   -> boolean           cek cepat TANPA memotong (untuk tombol Ready/Start); modal bila habis.
     UT.HeartsGate.showEmpty()                    modal "Hati habis" dengan hitung mundur hidup.

   Kebijakan: hanya 'hati-habis' yang memblokir. Gagal jaringan / belum login = lolos (server tidak bisa dipastikan; hati hanya
   batas lunak, bukan mata uang), tamu/lokal = tanpa batas (HeartsService.enabled() false). */
(function (g) {
  'use strict';
  var UT = g.UT = g.UT || {};
  if (UT.HeartsGate) return;

  function svc() { try { return UT.HeartsService && UT.HeartsService.get && UT.HeartsService.get(); } catch (e) { return null; } }
  function pad(n) { return (n < 10 ? '0' : '') + n; }
  function mmss(s) { s = Math.max(0, Math.ceil(s)); return pad(Math.floor(s / 60)) + ':' + pad(s % 60); }

  var CSS = '#hgate{position:fixed;inset:0;z-index:99999;display:flex;align-items:center;justify-content:center;background:rgba(8,5,12,.62);font-family:var(--font-body,system-ui,sans-serif)}' +
    '#hgate[hidden]{display:none}' +
    '#hgate .hg{min-width:min(86vw,360px);max-width:92vw;padding:22px 26px 20px;text-align:center;color:#fff;border-radius:16px;background:linear-gradient(180deg,#2a1f2e,#17111b);border:3px solid #f2b632;box-shadow:0 10px 40px rgba(0,0,0,.6),inset 0 0 0 2px rgba(0,0,0,.4)}' +
    '#hgate img{width:72px;height:auto;filter:grayscale(1) brightness(.75) drop-shadow(0 3px 2px rgba(0,0,0,.55))}' +
    '#hgate h3{margin:8px 0 4px;font:400 28px/1.1 var(--font-title,inherit);color:#ffd45a;text-shadow:0 2px 0 rgba(0,0,0,.6)}' +
    '#hgate p{margin:4px 0;font-size:16px;line-height:1.35;color:#e9e2ee}' +
    '#hgate .hgt{display:block;margin:8px 0 14px;font:400 34px/1 var(--font-title,inherit);color:#fff;text-shadow:0 2px 0 rgba(0,0,0,.6);letter-spacing:1px}' +
    '#hgate button{min-width:140px;padding:10px 22px;border:0;border-radius:10px;font:400 22px/1 var(--font-title,inherit);color:#1a1205;background:linear-gradient(180deg,#ffe07a,#f2b632);box-shadow:0 3px 0 #9a6a10;cursor:pointer}' +
    '#hgate button:active{transform:translateY(2px);box-shadow:0 1px 0 #9a6a10}' +
    '#hgate button:disabled{opacity:.55;cursor:default;transform:none}' +
    '#hgate .hgb{display:block;margin:0 auto 10px;font-size:19px;color:#fff;background:linear-gradient(180deg,#43c978,#1f8f4d);box-shadow:0 3px 0 #0f5a2e}' +
    '#hgate .hgb[hidden]{display:none}' +
    '#hgate .hgf{background:linear-gradient(180deg,#ffe07a,#f2b632);color:#1a1205;box-shadow:0 3px 0 #9a6a10}' +
    '#hgate .hgs{display:block;min-height:18px;margin:-4px 0 10px;font-size:13px;color:#b9aec4}' +
    '#hgate.ok img{filter:drop-shadow(0 3px 2px rgba(0,0,0,.55))}';

  var el = null, timer = 0, offChange = null;

  function build() {
    if (el) return el;
    var st = document.createElement('style'); st.textContent = CSS; document.head.appendChild(st);
    el = document.createElement('div'); el.id = 'hgate'; el.hidden = true;
    el.setAttribute('role', 'alertdialog'); el.setAttribute('aria-modal', 'true'); el.setAttribute('aria-label', 'Hati habis');
    el.innerHTML = '<div class="hg">' +
      '<img src="assets/images/ui/white-glyphs/paha-ayam.webp" alt="" draggable="false">' +
      '<h3 id="hgh">Hati habis</h3><p id="hgmsg">Hati berikutnya terisi dalam</p><span class="hgt" id="hgt">--:--</span>' +
      '<button type="button" class="hgb hgf" id="hgfree" hidden>KLAIM PAHA GRATIS</button>' +
      '<button type="button" class="hgb" id="hgbuy" hidden>BELI 1 PAHA</button><span class="hgs" id="hgs" aria-live="polite"></span>' +
      '<button type="button" id="hgok">OKE</button></div>';
    document.body.appendChild(el);
    el.querySelector('#hgok').addEventListener('click', hide);
    el.querySelector('#hgbuy').addEventListener('click', buy);
    el.querySelector('#hgfree').addEventListener('click', claimFree);
    el.addEventListener('click', function (e) { if (e.target === el) hide(); });
    return el;
  }
  function hide() {
    if (!el) return;
    el.hidden = true; clearInterval(timer); timer = 0;
    if (offChange) { offChange(); offChange = null; }
  }
  var mode = 'empty', busy = false, note = '';
  function tick() {
    var H = svc(); if (!H || !el) return;
    var s = H.snapshot(), t = el.querySelector('#hgt'), m = el.querySelector('#hgmsg'), h = el.querySelector('#hgh'),
        b = el.querySelector('#hgbuy'), st = el.querySelector('#hgs'), max = s.max || 5, n = s.hearts | 0;
    el.classList.toggle('ok', n > 0);
    h.textContent = n > 0 ? 'Paha Ayam' : 'Hati habis';
    if (n >= max) { m.textContent = n > max ? 'Stok paha melebihi batas, tidak ada isi ulang.' : 'Paha sudah penuh. Siap main!'; t.textContent = n + ' / ' + max; }
    else if (n > 0) { m.textContent = 'Paha berikutnya terisi dalam'; t.textContent = mmss(s.nextInSecs); }
    else { m.textContent = 'Hati berikutnya terisi dalam'; t.textContent = mmss(s.nextInSecs); }
    /* tombol beli: hanya bila stok < penuh dan jatah harian masih ada (buyLeft null = belum dimuat -> tampil, server yang memutuskan) */
    var left = s.buyLeft, show = n < max && (left == null || left > 0);
    b.hidden = !show; b.disabled = busy;
    var fr = el.querySelector('#hgfree'); fr.hidden = !s.dailyReady; fr.disabled = busy;
    b.textContent = 'BELI 1 PAHA · ' + (s.buyPrice || 1) + ' Emerald';
    st.textContent = note || (show && left != null ? 'Sisa beli hari ini: ' + left : (n < max && left === 0 ? 'Batas beli hari ini tercapai.' : ''));
  }
  var REASON = { 'gem-kurang': 'Emerald tidak cukup.', 'batas-harian': 'Batas beli hari ini tercapai.', 'sudah-penuh': 'Paha sudah penuh.',
    'jaringan': 'Gagal terhubung. Coba lagi.', 'belum-login': 'Masuk dulu untuk membeli.', 'mode-lokal': 'Masuk dulu untuk membeli.', 'sedang-diproses': '' };
  function claimFree() {
    var H = svc(); if (!H || busy) return;
    busy = true; note = ''; tick();
    H.dailyClaim().then(function (r) {
      busy = false;
      note = (r && r.ok) ? '+1 paha gratis! Datang lagi besok.' : (r && r.reason === 'sudah-klaim' ? 'Paha gratis hari ini sudah diambil.' : REASON.jaringan);
      tick();
    }, function () { busy = false; note = REASON.jaringan; tick(); });
  }
  function buy() {
    var H = svc(); if (!H || busy) return;
    busy = true; note = ''; tick();
    H.buy().then(function (r) {
      busy = false;
      note = (r && r.ok) ? '+1 paha! Emerald terpotong ' + (r.paid || 0) + '. Beli lagi hari ini lebih mahal.' : (REASON[r && r.reason] != null ? REASON[r && r.reason] : 'Gagal membeli.');
      tick();
    }, function () { busy = false; note = REASON.jaringan; tick(); });
  }
  function open() {
    if (typeof document === 'undefined' || !document.body) return;
    note = ''; build(); el.hidden = false;
    var H = svc(); if (H && H.get) H.get();   /* muat jatah beli terbaru */
    tick();
    clearInterval(timer); timer = setInterval(tick, 1000);
    var H = svc(); if (H && H.onChange && !offChange) offChange = H.onChange(tick);
    var b = el.querySelector('#hgok'); if (b && b.focus) b.focus();
  }
  function showEmpty() { open(); }
  /* Ketuk deret paha di lobi/status bar: status stok + beli paha. */
  function showShop() { var H = svc(); if (!H || !H.enabled()) return false; open(); return true; }

  /* Cek cepat dari proyeksi lokal (tanpa memotong). false = tampilkan modal. */
  function guard() {
    var H = svc();
    if (!H || !H.enabled() || H.canPlay()) return true;
    showEmpty(); return false;
  }

  /* Potong 1 hati di server. true = boleh mulai match. */
  function spend() {
    var H = svc();
    if (!H || !H.enabled()) return Promise.resolve(true);
    return H.consume().then(function (r) {
      if (r && r.ok) return true;
      if (r && r.reason === 'hati-habis') { showEmpty(); return false; }
      if (r && r.reason === 'sedang-diproses') return false;   /* ketukan ganda: permintaan pertama yang menentukan */
      return true;                                              /* jaringan/belum login: tidak bisa dipastikan -> lolos */
    }, function () { return true; });
  }

  UT.HeartsGate = { spend: spend, guard: guard, showEmpty: showEmpty, showShop: showShop, hide: hide, mmss: mmss };
})(typeof window !== 'undefined' ? window : this);

