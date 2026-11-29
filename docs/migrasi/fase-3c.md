# Fase 3c: `assets/js/pages` -> `src/pages`

Skrip yang bisa diulang: `python3 tools/migrasi/fase-3c.py`.

16 berkas halaman dipindah dengan `git mv` (rename 100%) ke `src/pages/` (datar: account, floatingsample, friendship-page, gameplay-loading, hadiah-misi, inventory-ore, inventory, leaderboard, mail, mode, play, profile, room, settings, shop-page, splash). Folder per halaman (`src/pages/<nama>/<nama>.js` + CSS + `components/`) dikerjakan di Fase 4, setelah CSS halaman ikut dirapikan.

## Rujukan yang ditulis ulang
- Literal relatif di 7 berkas JS dihitung ulang dari lokasi baru (mis. `../multiplayer/room-service.js` di `room.js` menjadi `../../assets/js/multiplayer/room-service.js`, karena multiplayer belum dipindah).
- Literal URL `assets/js/pages/...` diganti di 50 berkas (HTML, `sw.js`, tes).
- `preload-manifest.json` dibuat ulang.

## Tes
117 lulus, 4 merah yang sama dengan baseline. Penyesuaian: pola jalur terpisah `'assets', 'js', 'pages'` di `image-paths`, dan regex `import('../multiplayer/...')` di `room-module`.

## Verifikasi di Vite dev server
Semua `src`/`href` HTML ter-resolve; 0 literal relatif JS yang hilang; 0 literal `src/pages/...` tanpa berkasnya; 0 sisa rujukan `assets/js/pages`.
