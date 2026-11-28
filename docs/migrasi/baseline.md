# Baseline Fase 0 (commit 79b4ec1, branch vite-migrasi)

Patokan untuk membandingkan setiap fase migrasi Vite. Dicatat 29 Nov 2026.

## Repo
- Halaman HTML di root: 24 (dadu, efek, floatingsample, frame, friendship, gameplay, hadiah-misi, index, inventory, karakter, leaderboard, lobby, mail, mode, pet, play, powerup, profile, room, settings, shop, splash, tambang, tos)
- Tag `<script src>` klasik: 863
- Halaman `type="module"`: dadu, gameplay, mode, room, shop, splash
- JS di assets/js: 110 berkas, 36 memakai import/export
- Ukuran: assets/css 324 KB, assets/components 296 KB, assets/js 2896 KB (assets total 34 MB)
- Node: v22.23.5

## Tes (121 berkas): 117 lulus, 4 merah
Cara jalan: `for f in tests/*.test.js; do node $f; done`

| Tes merah | Gagal karena (assert string-match pada kode lama) |
| --- | --- |
| gameplay-loading | mencari `id="gl-wifi"` dan `id="gl-ms"` di markup loading |
| mode-module | pola handler `leave(kind)` + `ut:nav-heavy` tidak cocok |
| page-transition-loading | "navigation curtain handler exists" |
| store-card-status | badge kartu karakter belum memakai komponen HUD |

Keputusan Fase 0: keempatnya dibiarkan merah sebagai baseline. Gerbang tiap fase = hasil harus sama (117 lulus, 4 merah yang sama). Tes ini mengecek teks kode lama, jadi diperbarui hanya di fase yang menyentuh kodenya, dengan alasan tertulis di commit.

## Service worker
- VERSION: `ut-pwa-v609`; MEDIA_CACHE `ut-media` (permanen)
- CORE precache: 22 jalur (index.html, play.html, splash.html, css/js play + skeleton + gameplay-loading + splash, game-dialog, update-service, fonts.css, manifest, 3 awan svg, icon 192/512, pretty-url.js)
- Saat jalur CORE dipindah di Fase 2, 3 dan 6, daftar ini wajib ikut diubah; salah satu jalur 404 membuat SW gagal terpasang (itu yang terjadi di percobaan lama).

## Hosting dan runtime
- Jalan lokal: `npx http-server -p 30002`
- Vercel: statis, `outputDirectory: "."`, tanpa build; rewrites `/:t/:page/:id` ke `play.html?go=...`
- Electron: `main.js` memuat `index.html`

## Aturan gerbang
Tiap fase lulus jika: tes sama dengan baseline, tidak ada 404 di konsol, dan uji manual alur utama (docs bagian 8) bersih.
