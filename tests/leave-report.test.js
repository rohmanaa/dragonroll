require("./_boot-compat.js");
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = f => fs.readFileSync(path.join(root, f), 'utf8');
const t = (name, fn) => Promise.resolve().then(fn).then(() => console.log('ok - ' + name));

// modul ESM diuji dengan menghapus import & export-nya lalu dijalankan dengan window palsu
function load(opts) {
  const store = {}, reports = [], claims = [];
  const win = {
    localStorage: { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v); } },
    PlayerData: { profile: () => ({ name: 'Aa' }) },
    UT: { GameplayMatchGuard: { report: o => { reports.push(o); } }, Multiplayer: {} }
  };
  win.UT.Multiplayer.getClient = async () => ({ auth: { getSession: async () => ({ data: { session: opts.session === false ? null : {} } }) } });
  win.UT.Multiplayer.RoomService = {
    recentFinishedRooms: async () => opts.rooms || [],
    claimMissedResult: async (id, name) => { claims.push([id, name]); const r = (opts.results || {})[id]; if (r instanceof Error) throw r; return r; }
  };
  let src = read('src/multiplayer/leave-report.js').replace(/^import .*$/m, '').replace('const MP = window.UT.Multiplayer;', 'const MP = window.UT.Multiplayer;');
  const fn = new Function('window', src);
  fn(win);
  return { MP: win.UT.Multiplayer, store, reports, claims };
}

(async () => {
  await t('migrasi: menyerah & klaim memakai fungsi server, hanya room terverifikasi, izin hanya authenticated', () => {
    const sql = read('supabase/migrations/202612020001_leave_report.sql');
    assert.ok(/function public\.surrender_game_room\(p_room_id uuid, p_name text default null\)/.test(sql));
    assert.ok(/function public\.claim_missed_room_result\(p_room_id uuid, p_name text default null\)/.test(sql));
    assert.ok((sql.match(/_room_is_verified\(p_room_id\)/g) || []).length >= 2);
    assert.ok(/perform public\.exit_game_room\(p_room_id\)/.test(sql));
    assert.ok(/public\.submit_match_result\(/.test(sql), 'klaim memakai submit_match_result apa adanya');
    assert.ok(/revoke all on function public\.surrender_game_room\(uuid, text\) from public, anon/.test(sql));
    assert.ok(/grant execute on function public\.claim_missed_room_result\(uuid, text\) to authenticated/.test(sql));
    assert.ok(!/xp\s*=\s*/.test(sql.split('surrender_game_room')[1].split('claim_missed_room_result')[0]), 'menyerah tidak memberi XP');
  });
  await t('room-service: surrenderRoom jatuh ke exitRoom bila RPC belum ada; wrapper terdaftar', () => {
    const s = read('src/multiplayer/room-service.js');
    assert.ok(/async function surrenderRoom\(roomId,name\)[\s\S]*?surrender_game_room[\s\S]*?catch\(e\)\{return exitRoom\(roomId\)\}/.test(s));
    assert.ok(/surrenderRoom,recentFinishedRooms,claimMissedResult,/.test(s));
    assert.ok(/eq\('status','finished'\)/.test(s));
  });
  await t('exitToRoom: menyerah hanya bila game belum selesai, lalu keluar; app.js memanggil laporan saat tak ada match berjalan', () => {
    const m = read('src/gameplay/js/main.js');
    assert.ok(/\(!gameOver&&RS\.surrenderRoom\)\?RS\.surrenderRoom\(ROOM_CFG\.roomId,myProfileName\(\)\):RS\.exitRoom\(ROOM_CFG\.roomId\)/.test(m));
    const a = read('src/core/app.js');
    assert.ok(/leave-report\.js'\)\.then\(function \(\) \{ return win\.UT\.Multiplayer\.LeaveReport\.check\(\)/.test(a));
  });
  await t('tanpa sesi login: tidak memeriksa/membuat pemain', async () => {
    const e = load({ session: false, rooms: [{ id: 'r1' }] });
    assert.strictEqual(await e.MP.LeaveReport.check(), false); assert.strictEqual(e.claims.length, 0);
  });
  await t('room yang terlewat diklaim & dilaporkan sekali: kalah/menang + XP', async () => {
    const e = load({ rooms: [{ id: 'r1' }], results: { r1: { ok: true, missed: true, won: false, xp_gain: 40, points: 10 } } });
    assert.strictEqual(await e.MP.LeaveReport.check(), true);
    assert.deepStrictEqual(e.claims[0], ['r1', 'Aa']);
    assert.strictEqual(e.reports.length, 1); assert.strictEqual(e.reports[0].won, false);
    assert.ok(/Kalah · \+40 XP · \+10 poin/.test(e.reports[0].result));
    assert.strictEqual(await e.MP.LeaveReport.check(), false, 'kunjungan berikutnya: room itu tidak ditanyakan lagi');
    assert.strictEqual(e.claims.length, 1);
  });
  await t('already (sudah tercatat saat online) -> ditandai, TIDAK ada laporan', async () => {
    const e = load({ rooms: [{ id: 'r2' }], results: { r2: { ok: true, already: true, won: true } } });
    assert.strictEqual(await e.MP.LeaveReport.check(), false); assert.strictEqual(e.reports.length, 0);
    assert.ok(JSON.parse(e.store['ut-mp-claimed']).includes('r2'));
  });
  await t('jawaban final (room_not_verified) ditandai; error jaringan tidak ditandai (dicoba lagi)', async () => {
    const f = load({ rooms: [{ id: 'r3' }], results: { r3: { ok: false, reason: 'room_not_verified' } } });
    await f.MP.LeaveReport.check(); assert.ok(JSON.parse(f.store['ut-mp-claimed']).includes('r3'));
    const n = load({ rooms: [{ id: 'r4' }], results: { r4: new Error('net') } });
    assert.strictEqual(await n.MP.LeaveReport.check(), false); assert.ok(!n.store['ut-mp-claimed']);
  });
  await t('menang tampil sebagai laporan menang', async () => {
    const e = load({ rooms: [{ id: 'r5' }], results: { r5: { ok: true, missed: true, won: true, xp_gain: 120, points: 100 } } });
    await e.MP.LeaveReport.check(); assert.strictEqual(e.reports[0].title, 'Kamu menang!'); assert.strictEqual(e.reports[0].won, true);
  });
})().catch(e => { console.error(e); process.exit(1); });
