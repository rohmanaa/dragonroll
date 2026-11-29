# Fase 5: `gameplay/` dan `tambang-world/` ke `src/` dan `public/`

Skrip yang bisa diulang: `python3 tools/migrasi/fase-5.py`. 71 berkas dipindah dengan `git mv`; folder lama kosong dihapus. `gameplay.html` dan `tambang.html` tetap di root sebagai entri.

| Lama | Baru |
| --- | --- |
| `gameplay/js/**`, `gameplay/css/**` | `src/gameplay/js/**`, `src/gameplay/css/**` |
| `gameplay/assets/**` (maps, duel) | `public/gameplay/assets/**` (URL tetap `gameplay/assets/...`) |
| `tambang-world/js/**`, `css/**`, `tambang-README.md` | `src/tambang-world/...` |
| `tambang-world/fonts/**`, `images/**` | `public/tambang-world/...` (URL tetap) |

Aset statis yang jalurnya dibentuk saat runtime sengaja ke `public/` supaya URL-nya tidak berubah.

## Rujukan yang ditulis ulang
- URL di HTML (`gameplay.html`, `tambang.html`), literal relatif JS (18 berkas) dan `url()` relatif CSS (6 berkas), `frozen.txt`, tes, dan alat di `tools/`. `url()` dan `import` relatif dihitung ulang dari lokasi baru.
- Bentuk escape (`gameplay\/js`) dan jalur terpisah (`'gameplay','js'`) ikut diganti; `tests/_public-shim.js` memetakan jalur lama ke lokasi baru.
- `tests/power-rules.test.js`: pola `../../src/renderers/...` menjadi `../../renderers/...` (loader pindah satu tingkat lebih dalam).
- `public/assets/preload-manifest.json` dibuat ulang. Generator membaca ukuran dari git index, jadi jalankan `git add -A` dulu sebelum `tools/gen-preload-manifest.py`.
- `src/systems/game-integration.js` sengaja tidak diubah (dijaga tes `dice-registry-parity`); satu komentar di dalamnya masih menyebut `gameplay/js/skin-uv.js`.
- Catatan di `docs/`, `audit/`, `referensi/`, dan beberapa `readme.md` aset masih menyebut jalur lama (dokumentasi saja).

## Hasil uji
- Tes: 119 lulus, 4 gagal yang sama seperti baseline (gameplay-loading, mode-module, page-transition-loading, store-card-status).
- Pemeriksa rujukan: semua `src`/`href`, `url()`, dan `import` dari HTML, CSS, dan `src/` ada.
- Vite dev di browser otomatis: Gameplay, Tambang, Splash, Lobby, Room, Play, Mode, Shop, Profile, Powerup dibuka tanpa error halaman, 404, atau aset yang dibalas HTML.
- Tidak diuji: pertandingan sungguhan (dadu, FX, PVP, hasil), login, musik, multiplayer, `vite build`, Electron.

## Belum dipindah
`public/data/` tetap di tempat: isinya aset dan katalog per fitur yang jalurnya dibentuk saat runtime (`data/inventory/<kategori>/<id>/...`), dan sesuai rencana struktur memang berstatus statis di `public/`.
