/* Dragon Roll — src/gameplay/js/match-guard.js (Penjaga match vs Computer yang ditinggalkan; skrip klasik)
   Masalah: match vs Computer hanya hidup di memori tab. Tab ditutup / di-refresh / keluar di tengah match -> hasil tidak tercatat
   dan pemain tidak mendapat laporan. Modul ini:
   1) begin(token): tandai match CPU aktif di localStorage ('ut-cpu-active') + detak jantung tiap 5 dtk (ping).
   2) pagehide (bukan bfcache) menandai match "gone"; pageshow(persisted) membatalkan tanda itu.
   3) end(): dipanggil finishGame -> tanda dihapus (hasil normal dicatat main.js).
   4) reportAbandoned(): bila ada tanda milik sesi lain yang gone/basi (ping > 3 menit) DAN sudah ada giliran jalan -> dicatat ke server
      sebagai KALAH (submit_match_result won:false, token sama 'cpu:'+token sehingga tidak dobel) lalu tampil laporan "Match belum selesai".
   Dipanggil otomatis di awal begin() (gameplay) dan saat shell dimuat (lobby). Tidak menyentuh state gameplay.
     UT.GameplayMatchGuard.begin(token) / .provide(fn -> {moved:bool, ms:{...}}) / .end() / .reportAbandoned() */
(function (win, doc) {
  'use strict';
  var UT = win.UT = win.UT || {};
  if (UT.GameplayMatchGuard) return;
  var KEY = 'ut-cpu-active', PING_MS = 5000, STALE_MS = 180000, cur = '', timer = 0, provider = null, reporting = false;

  function read() { try { return JSON.parse(win.localStorage.getItem(KEY) || 'null'); } catch (e) { return null; } }
  function write(o) { try { win.localStorage.setItem(KEY, JSON.stringify(o)); } catch (e) {} }
  function drop() { try { win.localStorage.removeItem(KEY); } catch (e) {} }

  function snap() {
    var info = {}; try { info = (provider && provider()) || {}; } catch (e) {}
    return { token: cur, ping: Date.now(), gone: 0, moved: !!info.moved, players: info.players || 2, ms: info.ms || null, started: (read() && read().token === cur && read().started) || Date.now() };
  }
  function beat() { if (cur) { var m = snap(); write(m); } }

  function begin(token) {
    reportAbandoned(); /* sisa match lama (sesi lain) dilaporkan dulu sebelum tanda baru menimpa */
    cur = String(token || ''); if (!cur) return;
    beat(); clearInterval(timer); timer = setInterval(beat, PING_MS);
  }
  function end() { if (!cur) return; clearInterval(timer); timer = 0; var m = read(); if (m && m.token === cur) drop(); cur = ''; }
  function provide(fn) { provider = typeof fn === 'function' ? fn : null; }

  win.addEventListener('pagehide', function (e) {
    if (!cur || e.persisted) return;
    var m = snap(); m.gone = Date.now(); write(m);
  });
  win.addEventListener('pageshow', function (e) { if (cur && e.persisted) beat(); });

  /* ---------- laporan ---------- */
  function ensureStyles() {
    if (!doc.getElementById('ut-mg-css')) {
      var s = doc.createElement('style'); s.id = 'ut-mg-css';
      s.textContent = '#ut-mg{position:fixed;inset:0;z-index:99999;display:flex;align-items:center;justify-content:center;background:rgba(20,12,6,.72);font-family:var(--font-title,Georgia,serif)}'
        + '#ut-mg .b{box-sizing:border-box;width:min(92vw,460px);padding:22px 22px 20px;border-radius:18px;border:5px solid #8a6a40;background:linear-gradient(180deg,#e6d6b2,#d3bf94);box-shadow:inset 0 0 0 3px #f0e2c0,0 10px 30px rgba(0,0,0,.55);color:#3f2c1a;text-align:center}'
        + '#ut-mg .e{font-size:13px;letter-spacing:.12em;text-transform:uppercase;color:#7a5a35}#ut-mg h2{margin:4px 0 8px;font-size:30px;line-height:1.1;color:#9c2a1c}'
        + '#ut-mg p{margin:0 0 6px;font-size:17px;line-height:1.35}#ut-mg .r{margin:10px 0 14px;padding:8px 10px;border-radius:12px;background:#f1e6cd;border:2px solid #cdb58a;font-size:16px;min-height:22px}'
        + '#ut-mg button{min-width:160px;height:52px;padding:0 22px;font:700 22px/1 var(--font-title,Georgia,serif);color:#f6eccd;text-shadow:0 2px 0 rgba(0,0,0,.55);cursor:pointer}';
      (doc.head || doc.documentElement).appendChild(s);
    }
    if (!doc.getElementById('ut-mg-btn-css') && !doc.querySelector('link[href*="components/button/button.css"]')) {
      var l = doc.createElement('link'); l.id = 'ut-mg-btn-css'; l.rel = 'stylesheet';
      try { l.href = new URL('src/components/button/button.css', doc.baseURI).href; } catch (e) { return; }
      (doc.head || doc.documentElement).appendChild(l);
    }
  }
  /* Modal laporan umum: o = {won:bool|null, title, text}; mengembalikan elemen baris hasil (.r) untuk diisi. */
  function showReport(o) {
    o = o || {};
    ensureStyles();
    var d = doc.getElementById('ut-mg'); if (d) d.remove();
    var win_ = o.won === true;
    d = doc.createElement('div'); d.id = 'ut-mg'; d.setAttribute('role', 'dialog'); d.setAttribute('aria-modal', 'true'); d.setAttribute('aria-label', 'Laporan match');
    d.innerHTML = '<div class="b"><div class="e">Laporan match</div><h2' + (win_ ? ' style="color:#3f7a1a"' : '') + '>' + (o.title || 'Kamu kalah') + '</h2>'
      + '<p>' + (o.text || '') + '</p>'
      + '<div class="r" id="ut-mg-r">' + (o.result || '') + '</div>'
      + '<button type="button" class="ut-gl ut-c-g" id="ut-mg-ok">OK</button></div>';
    (doc.body || doc.documentElement).appendChild(d);
    d.querySelector('#ut-mg-ok').addEventListener('click', function () { d.remove(); });
    return d.querySelector('#ut-mg-r');
  }

  function reportAbandoned() {
    if (reporting) return false;
    var m = read(); if (!m || !m.token || m.token === cur) return false;
    var dead = !!m.gone || (Date.now() - (m.ping || 0)) > STALE_MS;
    if (!dead) return false; /* tab lain masih hidup */
    drop();
    if (!m.moved) return false; /* belum ada giliran jalan: tidak dihitung */
    var PD = win.PlayerData;
    if (!PD || typeof PD.serverMode !== 'function' || !PD.serverMode()) return false; /* tanpa akun login tidak dicatat (sama seperti match normal) */
    reporting = true;
    var out = showReport({ won: false, title: 'Kamu kalah', text: 'Match melawan Computer belum selesai saat game ditutup, jadi dihitung kalah.', result: 'Mencatat hasil…' }), ms = m.ms || {};
    var ST = { dice: ms.dice | 0, ladders: ms.ladders | 0, snakes: ms.snakes | 0, skills: ms.skills | 0, dragon_hits: ms.dragon_hits | 0, ingame_coins: 0, ingame_xp: 0, skill_ids: [] };
    var have = UT.Multiplayer && UT.Multiplayer.RoomService && UT.Multiplayer.RoomService.submitMatchResult;
    (have ? Promise.resolve() : Promise.all([
      import(new URL('src/multiplayer/room-service.js', doc.baseURI).href),
      import(new URL('src/multiplayer/progress-service.js', doc.baseURI).href)
    ])).then(function () {
      var RS = UT.Multiplayer && UT.Multiplayer.RoomService;
      if (!RS || !RS.submitMatchResult) throw new Error('no-service');
      return RS.submitMatchResult({ matchId: 'cpu:' + m.token, won: false, name: PD.profile().name, xpTotal: 0, roomId: null, mode: 'cpu', players: m.players || 2, stats: ST });
    }).then(function (r) {
      if (!out) return;
      if (r && r.duplicate) out.textContent = 'Hasil match ini sudah pernah dicatat.';
      else if (!r || r.ok === false || r.ignored) out.textContent = 'Hasil tercatat sebagai kalah (tanpa hadiah).';
      else out.textContent = 'Tercatat kalah · +' + (Number.isFinite(r.xp_gain) ? r.xp_gain : 0) + ' XP';
    }).catch(function () { if (out) out.textContent = 'Hasil gagal dicatat ke server.'; }).then(function () { reporting = false; });
    return true;
  }

  UT.GameplayMatchGuard = { begin: begin, end: end, provide: provide, reportAbandoned: reportAbandoned, report: showReport, _key: KEY };
})(window, document);
