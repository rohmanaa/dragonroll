# Fase 4: folder per halaman (JS + CSS khusus halaman)

Skrip yang bisa diulang: `python3 tools/migrasi/fase-4.py`. 39 berkas dipindah dengan `git mv` ke `src/pages/<halaman>/` (nama berkas tidak diubah).

| Halaman | Isi folder `src/pages/<halaman>/` |
| --- | --- |
| floatingsample | floatingsample.js, floatingsample.css |
| friendship | friendship-page.js, friendship.css |
| hadiah-misi | hadiah-misi.js, mission.css |
| inventory | inventory.js, inventory-ore.js, inventory.css |
| leaderboard | leaderboard.js, leaderboard.css |
| lobby | lobby.css, lobby-2.css, lobby-legacy.css |
| mail | mail.js, mail.css |
| mode | mode.js, mp-boot-mode.js, mode.css |
| play | play.js, gameplay-loading.js, gameplay-loading.css |
| profile | profile.js, account.js, profile.css, profile-legacy.css, account-hub.css |
| room | room.js, mp-boot-room.js, room.css, room-legacy.css |
| settings | settings.js, settings.css |
| shop | shop-page.js, shop.css |
| splash | splash.js, splash.css, night-fog.css |
| tos | tos.css |

## Tetap di `src/styles/`
CSS yang dipakai bersama atau oleh halaman di luar daftar: page, sub, bg, common, base, tokens, fonts, shared-ui, efek, item-mats, inv-tabbar, scene-bg, lobby-theme (tak terpakai), `components/`, `base/`, dan `pages/play.css` (juga dipakai gameplay.html yang dibekukan).
Halaman Dadu, Efek, Pet, Frame, Karakter, Powerup tidak punya JS/CSS sendiri di `src/`, jadi tidak dapat folder.

## Rujukan yang ditulis ulang
- Literal relatif JS dan `url()`/`@import` relatif CSS dihitung ulang dari lokasi baru (11 JS, 5 CSS), URL di HTML, `public/sw.js` (CORE), `frozen.txt`, `src/renderers/night-fog.js`, dan tes.
- Tes yang merakit jalur terpisah atau potongan jalur (`'pages/mail.js'`, `'src','pages','mode.js'`) diperbarui manual; `tests/_page.js` kini juga menyatukan CSS di `src/pages/<halaman>/`; `tests/pages-split.test.js` memeriksa `url()`/`import()` relatif ke folder halaman.
- `public/assets/preload-manifest.json` dibuat ulang (`tools/gen-preload-manifest.py`).

## Hasil uji
- Tes: 119 lulus, 4 gagal yang sama seperti baseline (gameplay-loading, mode-module, page-transition-loading, store-card-status).
- Pemeriksa rujukan: 0 `src/href`, `url()`, atau `import` yang putus.
- Vite dev di browser otomatis: 17 halaman dibuka langsung (splash, lobby, mail, friendship, hadiah-misi, leaderboard, settings, profile, shop, inventory, mode, room, floatingsample, tos, play, dadu, karakter) tanpa error halaman, 404, atau aset yang dibalas HTML.
- Tidak diuji: login sungguhan, musik, multiplayer, `vite build`, Electron.

## Belum dipindah
`gameplay/`, `tambang-world/`, `public/data/` (direncanakan terakhir).
