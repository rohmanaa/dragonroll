/* Ular Tangga Blok — src/gameplay/js/ready.js (Ready Screen pra-game: ACAK GILIRAN)
   Skrip klasik. Dimuat SETELAH src/gameplay/js/afk.js. Hanya presentasi + state urutan; tidak memuat logic gameplay.
     UT.GameplayReady.show(players, opts) -> Promise
        players: array objek pemain existing ({name,key,css,cpu,...}); modul menulis p.turnOrder (1..n), p.ready, p.autoReady.
        opts.face(p) -> url wajah (faceURL existing) ; opts.sfx(name) opsional ; opts.seconds (batas waktu memilih per pemain, default 10)
        opts.rng(): pengganti Math.random untuk uji.
     Alur:
       1. Muncul kartu sebanyak jumlah pemain, tertutup. Angka urutan (permutasi acak 1..n) sudah tersimpan di BELAKANG tiap kartu
          (posisi kiri-kanan tidak menentukan angka: bisa 1234, 1324, 2314, 4132, dst).
       2. Pemain memilih bergantian sesuai urutan kursi awal (pemain 1 dulu). Kartu yang sudah dipilih terkunci dan sedikit terangkat.
          Komputer memilih sendiri. Bila hanya tersisa satu kartu, kartu itu otomatis jadi milik pemain terakhir (tanpa menunggu).
          Pemain manusia yang diam sampai waktu habis dipilihkan kartu acak (tidak pernah stuck).
       3. Begitu semua kartu terpilih, SEMUA kartu ter-flip berurutan (1,2,3,...) menampilkan angka + nama pemain. Setelah semuanya terbuka,
          kartu tiap pemain manusia zoom SINEMATIK SERENTAK (latar digelapkan, sinar, miring 3D, kilau, angka "menghantam", percikan; "GILIRAN KE N"),
          masing-masing terbang dari posisi kartunya sendiri (POV kartu masing-masing). Komputer tidak di-zoom.
       4. Layar ditutup; resolve(array pemain berurutan sesuai giliran). p.turnOrder ditulis dari angka kartu yang sama.
     UT.GameplayReady.cancel() — tutup + bersihkan semua timer (restart/unload). */
(function (win, doc) {
  'use strict';
  var UT = win.UT = win.UT || {};
  if (UT.GameplayReady && UT.GameplayReady.show) return;
  var A = function () { return UT.GameplayAFK; };
  var root = null, run = null;

  var CSS = '#readyScreen{position:fixed;inset:0;z-index:40;display:flex;overflow:auto;background:rgba(27,42,59,.78);' +
    'padding:calc(12px + env(safe-area-inset-top,0px)) max(12px,env(safe-area-inset-right,0px)) calc(12px + env(safe-area-inset-bottom,0px)) max(12px,env(safe-area-inset-left,0px))}' +
    '#readyScreen .rd-box{margin:auto;width:min(560px,100%);background:#2a211b;border:4px solid #0f0b08;border-radius:8px;padding:14px 12px 16px;text-align:center;color:#fff;' +
    'box-shadow:inset 0 0 0 3px #6b5440;font-family:var(--font-display,inherit)}' +
    '#readyScreen .rk-pop{position:fixed;z-index:5;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:4px;pointer-events:none;transform-origin:center;will-change:transform;' +
    'background:var(--pop-art,none) center/100% 100% no-repeat;filter:drop-shadow(0 12px 18px rgba(0,0,0,.55)) drop-shadow(0 0 14px var(--pc,#ffd45a))}' +
    '#readyScreen .rk-pop>*{position:relative;color:#ffd45a;text-shadow:0 3px 0 rgba(10,6,24,.8);font-family:var(--gh-title,inherit)}' +
    '#readyScreen .rk-pop-t{font-size:15px;font-weight:800;letter-spacing:.08em}#readyScreen .rk-pop-n{font-size:72px;line-height:1}' +
    '#readyScreen .rk-pop-nm{max-width:78%;font-size:15px;font-weight:800;color:#fff3d0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}' +
    '#readyScreen .rd-sub{margin:0 0 10px;font-size:11px;opacity:.85;min-height:1.3em}' +
    '#readyScreen .rd-time{display:inline-block;min-width:54px;margin:0 0 10px;padding:6px 12px;font-size:22px;font-weight:700;background:#0f0b08;border:3px solid #6b5440;border-radius:6px;color:#fff}' +
    '#readyScreen .rd-time.low{color:#ff6b6b}' +
    /* kartu: sisi depan = penutup kartu (tertutup), sisi belakang = angka urutan + nama. flip 3D; kartu terpilih sedikit terangkat. */
    '#readyScreen .rk-grid{display:grid;grid-template-columns:repeat(var(--n,2),minmax(0,128px));justify-content:center;gap:10px;padding-top:12px}' +
    '#readyScreen .rk{position:relative;display:block;width:100%;height:clamp(120px,30vh,176px);padding:0;border:0;background:none;perspective:700px;cursor:default;font:inherit;color:inherit;-webkit-tap-highlight-color:transparent}' +
    '#readyScreen .rk.avail{cursor:pointer}' +
    '#readyScreen .rk:focus-visible{outline:3px solid #FFC21A;outline-offset:3px;border-radius:10px}' +
    '#readyScreen .rk-in{position:absolute;inset:0;transform-style:preserve-3d;-webkit-transform-style:preserve-3d;transform:translateY(var(--lift,0px)) rotateY(var(--rot,0deg));' +
    'transition:transform .5s cubic-bezier(.3,1.3,.5,1) var(--dl,0ms)}' +
    '#readyScreen .rk.avail:hover{--lift:-5px}' +
    '#readyScreen .rk.picked{--lift:-10px}' +
    '#readyScreen .rk.revealed{--rot:180deg}' +
    '#readyScreen .rk-f,#readyScreen .rk-b{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;min-width:0;' +
    'border:3px solid #0b1838;border-radius:10px;backface-visibility:hidden;-webkit-backface-visibility:hidden;overflow:hidden}' +
    '#readyScreen .rk-f{background:repeating-linear-gradient(45deg,#2f5fc8 0 8px,#2a54b4 8px 16px);box-shadow:inset 0 0 0 3px #5e90f0,0 6px 0 rgba(0,0,0,.28)}' +
    '#readyScreen .rk.picked .rk-f{border-color:var(--pc,#f1d04a);box-shadow:inset 0 0 0 3px #5e90f0,0 0 14px var(--pc,#f1d04a),0 12px 0 rgba(0,0,0,.22)}' +
    '#readyScreen .rk-q{font-size:clamp(34px,9vh,56px);line-height:1;font-weight:800;color:#ffd23f;text-shadow:0 3px 0 #0b1838}' +
    '#readyScreen .rk-who{display:none;flex-direction:column;align-items:center;gap:4px;max-width:100%}' +
    '#readyScreen .rk.picked .rk-q{display:none}#readyScreen .rk.picked .rk-who{display:flex}' +
    '#readyScreen .rk-av{width:44px;height:44px;border:3px solid var(--pc,#6b5440);border-radius:6px;background:#0e1b3d}' +
    '#readyScreen .rk-wn{max-width:100%;padding:0 4px;font-size:11px;font-weight:700;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;text-shadow:0 2px 0 #0b1838}' +
    '#readyScreen .rk-b{transform:rotateY(180deg);background:linear-gradient(#24418a,#1d3470);border-color:var(--pc,#0b1838);box-shadow:inset 0 0 0 3px rgba(120,160,235,.3),0 0 12px var(--pc,transparent)}' +
    '#readyScreen .rk-no{font-size:clamp(52px,15vh,84px);line-height:1;font-weight:800;color:#ffd23f;text-shadow:0 4px 0 #0b1838}' +
    '#readyScreen .rk-nm{max-width:100%;padding:0 6px;font-size:13px;font-weight:700;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;text-shadow:0 2px 0 #0b1838}' +
    '#readyScreen .rk.first .rk-b{box-shadow:inset 0 0 0 3px rgba(255,210,63,.6),0 0 18px #FFC21A}' +
    /* flip: dua fase (depan 0->90deg, belakang -90->0deg), sudut akhir 0deg => angka tidak pernah terbalik/mirror */
    '#readyScreen .rk.revealed{--rot:0deg}' +
    '#readyScreen .rk .rk-b{transform:rotateY(-90deg);visibility:hidden;backface-visibility:visible;-webkit-backface-visibility:visible}' +
    '#readyScreen .rk.revealed .rk-f{animation:rkOut .25s ease-in var(--dl,0ms) both}' +
    '#readyScreen .rk.revealed .rk-b{animation:rkIn .25s ease-out calc(var(--dl,0ms) + .25s) both}' +
    '@keyframes rkOut{from{transform:rotateY(0);visibility:visible}99%{transform:rotateY(90deg);visibility:visible}to{transform:rotateY(90deg);visibility:hidden}}' +
    '@keyframes rkIn{from{transform:rotateY(-90deg);visibility:visible}to{transform:rotateY(0);visibility:visible}}' +
    '@media (prefers-reduced-motion:reduce){#readyScreen .rk.revealed .rk-f,#readyScreen .rk.revealed .rk-b{animation-duration:.01s}}' +
    '@media (prefers-reduced-motion:reduce){#readyScreen .rk-in{transition:none}}' +
    /* zoom sinematik: latar digelapkan (vinyet), sinar berputar, kartu miring 3D + kilau, angka menghantam, percikan */
    "#readyScreen .rd-box{transition:filter .45s ease}#readyScreen.rk-focus .rd-box{filter:brightness(.5) blur(2px)}" +
    "#readyScreen .rk-spot{position:fixed;inset:0;z-index:3;pointer-events:none;opacity:0;background:radial-gradient(ellipse at 50% 50%,rgba(255,255,255,.07) 0,rgba(6,4,18,.55) 48%,rgba(3,2,10,.92) 100%)}" +
    "#readyScreen .rk-rays{position:fixed;width:110vmax;height:110vmax;z-index:4;pointer-events:none;opacity:0;mix-blend-mode:screen;background:repeating-conic-gradient(from 0deg,rgba(255,212,90,.34) 0 5deg,transparent 5deg 16deg);background:repeating-conic-gradient(from 0deg,color-mix(in srgb,var(--pc,#ffd45a) 40%,transparent) 0 5deg,transparent 5deg 16deg);-webkit-mask:radial-gradient(circle,#000 0,transparent 56%);mask:radial-gradient(circle,#000 0,transparent 56%)}" +
    "#readyScreen .rk-pop{backface-visibility:hidden}" +
    "#readyScreen .rk-shine{position:absolute;inset:0;overflow:hidden;pointer-events:none;-webkit-mask:var(--pop-art,none) center/100% 100% no-repeat;mask:var(--pop-art,none) center/100% 100% no-repeat}" +
    "#readyScreen .rk-shine>i{position:absolute;top:-10%;bottom:-10%;left:0;width:42%;background:linear-gradient(90deg,transparent,rgba(255,255,255,.85),transparent);mix-blend-mode:overlay;transform:translateX(-160%) skewX(-18deg)}" +
    "#readyScreen .rk-pop-n{display:inline-block;will-change:transform}" +
    "#readyScreen .rk-spark{position:fixed;width:10px;height:10px;margin:-5px 0 0 -5px;z-index:6;pointer-events:none;opacity:0;border-radius:50%;background:radial-gradient(circle,#fff 0,var(--pc,#ffd45a) 55%,transparent 72%);box-shadow:0 0 10px var(--pc,#ffd45a)}" +
    /* landscape pendek: kartu dikecilkan agar muat tanpa scroll */
    '@media (orientation:landscape) and (max-height:430px){#readyScreen .rd-box{padding:8px 10px 10px}#readyScreen .rd-sub{margin:2px 0 4px;font-size:10px}' +
    '#readyScreen .rd-time{margin:0 0 4px;padding:2px 10px;font-size:16px}#readyScreen .rk-grid{gap:8px;padding-top:10px}#readyScreen .rk{height:clamp(96px,36vh,140px)}' +
    '#readyScreen .rk-no{font-size:clamp(40px,13vh,60px)}#readyScreen .rk-av{width:34px;height:34px}#readyScreen .rk-nm{font-size:11px}#readyScreen .rk-wn{font-size:10px}}';

  function injectCSS() {
    if (doc.getElementById('readyCSS')) return;
    var s = doc.createElement('style'); s.id = 'readyCSS'; s.textContent = CSS; doc.head.appendChild(s);
  }
  function el(tag, cls, txt) { var e = doc.createElement(tag); if (cls) e.className = cls; if (txt != null) e.textContent = txt; return e; }

  function cancel() {
    if (run) { try { if (A()) run.ids.forEach(A().clear); } catch (e) {} var r = run; run = null; r.cancelled = true; }
    if (root && root.parentNode) root.parentNode.removeChild(root);
    root = null;
  }

  function show(players, opts) {
    opts = opts || {};
    cancel(); injectCSS();
    var secs = opts.seconds || 10, n = players.length, ids = [], slots = [];
    var ctx = run = { ids: ids, cancelled: false };
    var rng = opts.rng || Math.random;
    function reg(id) { if (ids.indexOf(id) < 0) ids.push(id); return id; }
    function sfx(name) { if (opts.sfx) { try { opts.sfx(name); } catch (e) {} } }
    return new Promise(function (resolve) {
      players.forEach(function (p) { p.ready = false; p.autoReady = false; p.turnOrder = 0; });

      /* angka urutan acak (Fisher-Yates) dihitung SEKALI; nums[slot] = angka di belakang kartu ke-slot */
      var nums = players.map(function (p, i) { return i + 1; });
      for (var j = nums.length - 1; j > 0; j--) { var r = Math.floor(rng() * (j + 1)), t = nums[j]; nums[j] = nums[r]; nums[r] = t; }

      root = el('section'); root.id = 'readyScreen'; root.setAttribute('role', 'dialog'); root.setAttribute('aria-modal', 'true'); root.setAttribute('aria-label', 'Acak giliran'); root.setAttribute('data-map', opts.map === 'nether' || opts.map === 'end' ? opts.map : 'world');
      var box = el('div', 'rd-box'); root.appendChild(box);
      var sub = el('div', 'rd-sub'); sub.setAttribute('aria-live', 'polite');
      var message = el('p', 'rd-msg'); sub.appendChild(message); box.appendChild(sub);
      var time = el('div', 'rd-time'); time.setAttribute('role', 'timer'); sub.appendChild(time);
      var grid = el('div', 'rk-grid'); grid.style.setProperty('--n', n); box.appendChild(grid);
      function setMessage(text) {
        message.textContent = text;
        sub.classList.toggle('rd-picking', text.indexOf('Giliran kamu memilih') === 0);
        sub.classList.toggle('rd-shuffling', text.indexOf('Kartu diacak') === 0);
      }

      function renderRoster() {} /* daftar pemain di bawah kartu dihapus: status ada di pesan atas & kartu */

      function updateTimer(s) {
        time.setAttribute('aria-label', 'Sisa waktu memilih ' + s + ' detik');
        time.style.setProperty('--rd-progress', Math.max(0, Math.min(100, s / secs * 100)) + '%');
      }
      updateTimer(secs);

      for (var i = 0; i < n; i++) {
        (function (si) {
          var b = el('button', 'rk'); b.type = 'button'; b.disabled = true; b.setAttribute('aria-label', 'Kartu ' + (si + 1) + ', belum dipilih');
          b.style.setProperty('--shuffle-x', (((n - 1) / 2 - si) * 224) + 'px');
          b.style.setProperty('--shuffle-y', (-si * 5) + 'px');
          b.style.setProperty('--shuffle-swing', (si % 2 ? -70 : 70) + 'px');
          b.style.setProperty('--shuffle-rotation', (si % 2 ? -7 : 7) + 'deg');
          var inner = el('div', 'rk-in');
          var f = el('div', 'rk-f'), q = el('div', 'rk-q', '?'), who = el('div', 'rk-who'), av = el('img', 'rk-av'), wn = el('div', 'rk-wn');
          av.alt = ''; who.appendChild(av); who.appendChild(wn); f.appendChild(q); f.appendChild(who);
          var bk = el('div', 'rk-b'), no = el('div', 'rk-no', String(nums[si])), nm = el('div', 'rk-nm');
          bk.appendChild(no); bk.appendChild(nm);
          inner.appendChild(f); inner.appendChild(bk); b.appendChild(inner); grid.appendChild(b);
          var s = { i: si, num: nums[si], b: b, av: av, wn: wn, nm: nm, owner: null };
          slots.push(s);
          b.addEventListener('click', function () {
            if (ctx.cancelled || s.owner || !canPick) return;
            var p = players[turn]; if (!p || p.cpu) return;
            take(s, p, false);
          });
        })(i);
      }

      var turn = 0, canPick = false, finished = false;
      function free() { return slots.filter(function (s) { return !s.owner; }); }
      function setAvail(on) {
        canPick = on;
        slots.forEach(function (s) { var a = on && !s.owner; s.b.disabled = !a; s.b.classList.toggle('avail', a); });
      }
      function clearPickTimers() { ['pick', 'pick-cpu', 'pick-auto'].forEach(function (id) { A().clear(id); }); }
      function randomFree() { var f = free(); return f[Math.floor(rng() * f.length)]; }

      function nextPicker() {
        if (ctx.cancelled || finished) return;
        if (turn >= n) { allPicked(); return; }
        var p = players[turn], f = free();
        if (f.length === 1) { /* tinggal satu kartu: otomatis, tanpa menunggu pemain */
          setAvail(false); time.classList.remove('active'); setMessage('Kartu terakhir untuk ' + p.name); renderRoster(p, false);
          A().start(reg('pick-auto'), 700, function () { take(f[0], p, true); }); return;
        }
        if (p.cpu) {
          setAvail(false); time.classList.remove('active'); setMessage(p.name + ' sedang memilih…'); renderRoster(p, false);
          A().start(reg('pick-cpu'), 700 + Math.floor(rng() * 500), function () { take(randomFree(), p, true); }); return;
        }
        setMessage('Giliran kamu memilih — ketuk satu kartu'); time.classList.add('active'); updateTimer(secs); time.classList.remove('low'); renderRoster(p, false);
        setAvail(true);
        var fs = f[0]; if (fs) { try { fs.b.focus({ preventScroll: true }); } catch (e) {} }
        A().start(reg('pick'), secs * 1000, function () { take(randomFree(), p, true); }, function (s) {
          updateTimer(s); time.classList.toggle('low', s <= 3);
        });
      }

      /* Zoom SINEMATIK kartu milik pemain (POV), dipanggil SETELAH semua kartu terbuka. Dipakai SERENTAK untuk semua pemain manusia: tiap kartu
         terbang dari posisinya sendiri ke slot tengah-layar ke-i dari h (rata kiri-kanan), jadi tidak saling tumpuk. Efek: sinar berputar di belakang,
         miring 3D (overshoot lalu melayang pelan mendekat), kilau menyapu, angka "menghantam", percikan. Murni visual (WAAPI).
         Mengembalikan durasi (ms) bila animasi jalan, 0 bila tidak. */
      var POP_MS = 2700;
      function popCalm() { try { return !!(win.matchMedia && win.matchMedia('(prefers-reduced-motion: reduce)').matches); } catch (e) { return false; } }
      function popCard(s, p, i, h) {
        try {
          var r = s.b.getBoundingClientRect(); if (!r.width || !s.b.animate) return 0;
          var calm = popCalm(), dur = calm ? 1 : POP_MS, pc = p.css || '#f1d04a';
          var pop = el('div', 'rk-pop'), rays = el('div', 'rk-rays'), shine = el('div', 'rk-shine'), bar = el('i'); var nodes = [pop, rays];
          pop.style.cssText = 'left:' + r.left + 'px;top:' + r.top + 'px;width:' + r.width + 'px;height:' + r.height + 'px';
          pop.style.setProperty('--pc', pc); rays.style.setProperty('--pc', pc);
          shine.appendChild(bar);
          var tag = el('small', 'rk-pop-t', 'GILIRAN KE'), no = el('b', 'rk-pop-n', String(s.num)), nm = el('span', 'rk-pop-nm', p.name);
          pop.appendChild(shine); pop.appendChild(tag); pop.appendChild(no); pop.appendChild(nm);
          root.appendChild(rays); root.appendChild(pop);
          s.b.style.visibility = 'hidden';
          var vw = win.innerWidth, vh = win.innerHeight, k = Math.min(vh * 0.72 / r.height, (vw * 0.9 / h) / r.width, 3.2);
          var tx = vw * (i + 1) / (h + 1), ty = vh / 2;
          var dx = tx - (r.left + r.width / 2), dy = ty - (r.top + r.height / 2);
          function T(x, y, sc, ry, rx, rz) { return 'perspective(1000px) translate(' + x + 'px,' + y + 'px) scale(' + sc + ') rotateY(' + ry + 'deg) rotateX(' + rx + 'deg) rotateZ(' + rz + 'deg)'; }
          var anim = pop.animate([
            { transform: T(0, 0, 1, 0, 0, 0), offset: 0, easing: 'cubic-bezier(.16,1,.3,1)' },              /* melesat ke tengah lalu melambat */
            { transform: T(dx, dy, k * 1.1, -16, 4, -3), offset: .24, easing: 'cubic-bezier(.3,1.4,.5,1)' }, /* overshoot, miring */
            { transform: T(dx, dy, k, 8, -2, 1), offset: .38, easing: 'ease-in-out' },                        /* mendarat */
            { transform: T(dx, dy - 8, k * 1.07, -5, 3, 0), offset: .8, easing: 'cubic-bezier(.5,0,.9,.4)' },/* melayang pelan, kamera mendekat */
            { transform: T(0, 0, 1, 0, 0, 0), offset: 1 }
          ], { duration: dur, fill: 'both' });
          rays.style.left = tx + 'px'; rays.style.top = ty + 'px';
          rays.animate([
            { transform: 'translate(-50%,-50%) rotate(0deg) scale(.35)', opacity: 0 },
            { transform: 'translate(-50%,-50%) rotate(35deg) scale(1)', opacity: .8, offset: .3 },
            { transform: 'translate(-50%,-50%) rotate(120deg) scale(1.1)', opacity: .8, offset: .8 },
            { transform: 'translate(-50%,-50%) rotate(150deg) scale(1.2)', opacity: 0 }
          ], { duration: dur, fill: 'both' });
          bar.animate([
            { transform: 'translateX(-160%) skewX(-18deg)' }, { transform: 'translateX(-160%) skewX(-18deg)', offset: .36 },
            { transform: 'translateX(330%) skewX(-18deg)', offset: .62 }, { transform: 'translateX(330%) skewX(-18deg)' }
          ], { duration: dur, fill: 'both' });
          [tag, nm].forEach(function (n2) { n2.animate([{ opacity: 0 }, { opacity: 0, offset: .24 }, { opacity: 1, offset: .38 }, { opacity: 1, offset: .78 }, { opacity: 0 }], { duration: dur, fill: 'both' }); });
          no.animate([
            { transform: 'scale(.3)', opacity: 0 }, { transform: 'scale(.3)', opacity: 0, offset: .22 },
            { transform: 'scale(1.5)', opacity: 1, offset: .34, easing: 'cubic-bezier(.2,1.6,.4,1)' },
            { transform: 'scale(1)', opacity: 1, offset: .46 }, { transform: 'scale(1)', opacity: 1, offset: .78 }, { transform: 'scale(1)', opacity: 0 }
          ], { duration: dur, fill: 'both' });
          if (!calm) for (var q = 0; q < 12; q++) { /* percikan memancar saat kartu mendarat */
            var sp = el('div', 'rk-spark'); sp.style.setProperty('--pc', pc); sp.style.left = tx + 'px'; sp.style.top = ty + 'px'; root.appendChild(sp); nodes.push(sp);
            var ang = (q / 12) * Math.PI * 2 + Math.random() * .4, dist = 120 + Math.random() * 180;
            sp.animate([{ opacity: 1, transform: 'translate(0,0) scale(1.2)' }, { opacity: 0, transform: 'translate(' + Math.cos(ang) * dist + 'px,' + Math.sin(ang) * dist + 'px) scale(.2)' }],
              { delay: dur * .3, duration: 800, easing: 'cubic-bezier(.1,.8,.3,1)', fill: 'both' });
          }
          var done = function () { s.b.style.visibility = ''; nodes.forEach(function (n2) { if (n2.parentNode) n2.parentNode.removeChild(n2); }); };
          anim.onfinish = done; anim.oncancel = done;
          reg('pop-clean-' + i); A().start('pop-clean-' + i, dur + 200, done);
          return dur;
        } catch (e) { return 0; }
      }

      function take(s, p, auto) {
        if (ctx.cancelled || finished || !s || s.owner) return;
        clearPickTimers(); setAvail(false);
        s.owner = p; p.turnOrder = s.num; p.ready = true; p.autoReady = !!auto;
        s.b.style.setProperty('--pc', p.css || '#f1d04a'); s.b.classList.add('picked');
        try { s.av.src = opts.face ? opts.face(p) : ''; } catch (e) {}
        s.wn.textContent = p.name; s.nm.textContent = p.name;
        s.b.setAttribute('aria-label', 'Kartu ' + (s.i + 1) + ', dipilih ' + p.name);
        if (!auto) sfx('pop'); else sfx('shuffleTick');
        renderRoster(null, false);
        turn++;
        A().start(reg('pick-next'), 450, nextPicker); /* jeda singkat: kartu terangkat terlihat dulu (zoom baru setelah SEMUA kartu terpilih) */
      }

      function allPicked() {
        if (finished) return; finished = true; setAvail(false); time.classList.remove('active'); renderRoster(null, true);
        setMessage('Membuka kartu…');
        var ordered = players.slice().sort(function (a, b) { return a.turnOrder - b.turnOrder; });
        function finish(delay) { A().start(reg('pick-done'), delay, function () { if (ctx.cancelled) return; root.classList.remove('rk-focus'); cancel(); resolve(ordered); }); }
        /* Alur: SEMUA kartu terpilih -> SEMUA kartu dibuka (flip berurutan 1,2,3,...) -> baru kartu tiap pemain manusia zoom sinematik SERENTAK. */
        var mine = slots.filter(function (s) { return s.owner && !s.owner.cpu; });
        function zoom() {
          if (ctx.cancelled) return;
          var spot = el('div', 'rk-spot'), dur = 0;
          root.classList.add('rk-focus'); root.appendChild(spot);
          mine.forEach(function (s, i) { dur = Math.max(dur, popCard(s, s.owner, i, mine.length)); });
          if (!dur) { root.classList.remove('rk-focus'); if (spot.parentNode) spot.parentNode.removeChild(spot); finish(1400); return; }
          try { spot.animate([{ opacity: 0 }, { opacity: 1, offset: .2 }, { opacity: 1, offset: .82 }, { opacity: 0 }], { duration: dur, fill: 'both' }); } catch (e) {}
          A().start(reg('pick-unfocus'), dur + 200, function () { root.classList.remove('rk-focus'); if (spot.parentNode) spot.parentNode.removeChild(spot); });
          sfx('revealFirst');
          finish(dur + 300);
        }
        function reveal() {
          if (ctx.cancelled) return;
          slots.forEach(function (s) { /* flip berurutan menurut angka: 1, 2, 3, ... */
            s.b.style.setProperty('--dl', ((s.num - 1) * 140) + 'ms'); s.b.classList.add('revealed');
            if (s.num === 1) s.b.classList.add('first');
            s.b.setAttribute('aria-label', 'Giliran ' + s.num + ': ' + s.owner.name);
          });
          sfx('revealFirst'); setMessage('Urutan giliran sudah ditentukan!'); renderRoster(null, true);
          var flipEnd = (n - 1) * 140 + 500 + 250; /* flip kartu terakhir selesai */
          if (mine.length) A().start(reg('pick-zoom0'), flipEnd + 450, zoom); /* jeda sejenak: semua angka terlihat dulu */
          else finish(flipEnd + 1400);
        }
        A().start(reg('pick-flip'), 600, reveal); /* jeda singkat: semua kartu terpilih terlihat dulu */
      }

      doc.body.appendChild(root);
      renderRoster(null, false);
      var animateShuffle = true;
      try { animateShuffle = !(win.matchMedia && win.matchMedia('(prefers-reduced-motion: reduce)').matches); } catch (e) {}
      if (animateShuffle) {
        setMessage('Kartu diacak…');
        grid.classList.add('shuf');
        A().start(reg('shuffle'), 3100, function () {
          if (ctx.cancelled) return;
          grid.classList.remove('shuf');
          nextPicker();
        });
      } else nextPicker();
    });
  }
  UT.GameplayReady = { show: show, cancel: cancel };
})(window, document);

