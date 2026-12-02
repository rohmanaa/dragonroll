// Laporan match online yang terlewat: pemain offline saat match selesai (tab ditutup, koneksi putus, keluar aplikasi) tetap anggota room.
// Saat kembali ke lobby, room 'finished' (<24 jam) yang belum dikreditkan diklaim ke server (hasil menang/kalah dihitung SERVER dari
// snapshot room) lalu ditampilkan lewat modal laporan. Satu room hanya diurus sekali per perangkat (localStorage) dan sekali di server (kredit).
import './room-service.js';
const MP = window.UT.Multiplayer;
const KEY = 'ut-mp-claimed';
const FINAL = ['not_member', 'room_not_finished', 'too_old', 'room_not_verified', 'no_result']; // jawaban pasti: jangan tanya lagi
function seen() { try { return JSON.parse(window.localStorage.getItem(KEY) || '[]'); } catch (e) { return []; } }
function mark(id) { try { const a = seen().filter(x => x !== id); a.push(id); window.localStorage.setItem(KEY, JSON.stringify(a.slice(-20))); } catch (e) {} }
function text(r) {
  if (r.ignored) return 'Hasil tercatat (tanpa hadiah tambahan).';
  const xp = Number.isFinite(r.xp_gain) ? r.xp_gain : 0, pt = Number.isFinite(r.points) ? r.points : 0;
  return (r.won ? 'Menang' : 'Kalah') + ' · +' + xp + ' XP · +' + pt + ' poin';
}
async function check() {
  const G = window.UT && window.UT.GameplayMatchGuard;
  if (!G || typeof G.report !== 'function') return false;
  const c = await MP.getClient(), s = await c.auth.getSession();
  if (!s.data || !s.data.session) return false; // tanpa sesi: jangan membuat pemain anonim hanya untuk memeriksa
  const rooms = await MP.RoomService.recentFinishedRooms();
  const done = seen();
  const PD = window.PlayerData, name = PD && PD.profile ? PD.profile().name : null;
  for (const room of rooms) {
    if (done.indexOf(room.id) > -1) continue;
    let r;
    try { r = await MP.RoomService.claimMissedResult(room.id, name); } catch (e) { return false; } // jaringan/server error: coba lagi lain kali
    if (!r) return false;
    if (r.ok === false && FINAL.indexOf(r.reason) < 0) return false;
    mark(room.id);
    if (r.ok && !r.already) {
      G.report({
        won: !!r.won, title: r.won ? 'Kamu menang!' : 'Kamu kalah',
        text: 'Match online selesai saat kamu tidak ada di game (keluar, koneksi putus, atau tab ditutup). Pionmu dimainkan otomatis.',
        result: text(r)
      });
      return true; // satu laporan per kunjungan
    }
  }
  return false;
}
MP.LeaveReport = { check, _key: KEY };
