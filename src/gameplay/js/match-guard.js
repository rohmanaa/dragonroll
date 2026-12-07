/* Dragon Roll — src/gameplay/js/match-guard.js (Penjaga match vs Computer yang ditinggalkan; skrip klasik)
   Masalah: match vs Computer hanya hidup di memori tab. Tab ditutup / di-refresh / keluar di tengah match -> hasil tidak tercatat
   dan pemain tidak mendapat laporan. Modul ini:
   1) begin(token): tandai match CPU aktif di localStorage ('ut-cpu-active') + detak jantung tiap 5 dtk (ping).
   2) pagehide (bukan bfcache) menandai match "gone"; pageshow(persisted) membatalkan tanda itu.
   3) end(): dipanggil finishGame -> tanda dihapus (hasil normal dicatat main.js).
   4) reportAbandoned(): bila ada tanda milik sesi lain yang gone/basi (ping > 3 menit) DAN sudah ada giliran jalan -> dicatat ke server
      sebagai KALAH (submit_match_result won:false, token sama 'cpu:'+token sehingga tidak dobel) lalu tampil laporan "Match belum selesai" lewat modal hasil gameplay (#win).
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

  /* ---------- laporan ----------
     TIDAK ada dialog buatan sendiri lagi: laporan memakai modal hasil (#win, status kalah/menang) milik gameplay, jadi tampilannya SAMA dengan modal
     kalah/menang biasa. Halaman gameplay mendaftarkan penyaji lewat setUI(fn). Bila laporan muncul saat belum ada penyaji (shell/lobi), laporan disimpan
     ('ut-mg-pending', maks 24 jam) dan ditampilkan begitu gameplay dibuka. */
  var ui = null, PEND_KEY = 'ut-mg-pending', PEND_TTL = 86400000;
  function readPending() { try { return JSON.parse(win.localStorage.getItem(PEND_KEY) || 'null'); } catch (e) { return null; } }
  function dropPending() { try { win.localStorage.removeItem(PEND_KEY); } catch (e) {} }
  /* Modal laporan umum: o = {won:bool|null, title, text, result}; mengembalikan objek dengan .textContent (baris hasil) untuk diisi/diperbarui. */
  function showReport(o) {
    o = o || {};
    if (ui) { try { var el = ui(o); if (el) return el; } catch (e) {} }
    var rec = { won: o.won === true, title: o.title || 'Kamu kalah', text: o.text || '', result: o.result || '', ts: Date.now() };
    function save() { try { win.localStorage.setItem(PEND_KEY, JSON.stringify(rec)); } catch (e) {} }
    save();
    return { get textContent() { return rec.result; }, set textContent(v) { rec.result = String(v); save(); } };
  }
  function flushPending() {
    var rec = readPending(); if (!rec) return false;
    dropPending();
    if (!rec.ts || Date.now() - rec.ts > PEND_TTL) return false;
    showReport(rec); return true;
  }
  function setUI(fn) { ui = typeof fn === 'function' ? fn : null; if (ui) flushPending(); }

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

  UT.GameplayMatchGuard = { begin: begin, end: end, provide: provide, reportAbandoned: reportAbandoned, report: showReport, setUI: setUI, _key: KEY, _pendingKey: PEND_KEY };
})(window, document);
