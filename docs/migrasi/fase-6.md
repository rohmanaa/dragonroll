# Fase 6: `vite build` ke `dist/` dan Electron memuat `dist/`

Status: **konfigurasi ditulis, belum pernah dijalankan** (sesi penulis tidak bisa memasang paket). Jalankan di laptop: `npm install && npm run build`.

## Yang berubah
- `vite.config.mjs`: `base './'`, `build.outDir 'dist'`, `assetsDir 'bundle'` (nama `assets` bentrok dengan `public/assets`), semua `*.html` di root jadi entri MPA.
- Plugin `copy-src` menyalin `src/` apa adanya ke `dist/src/`: skrip klasik `<script src>` tidak dibundel Vite dan tidak disalin otomatis, jadi URL `src/...` tetap benar.
- `three` ditandai `external` pada build (alias dev tetap untuk `serve`). Peta modul (`importmap`) di `gameplay.html`, `powerup.html`, `shop.html` menyelesaikannya saat runtime, sehingga Three.js tetap satu instans. Semua pemakai `three` (power-3d, dice-kit via shop/gameplay) dimuat dari halaman yang punya importmap.
- `package.json`: `build` = `vite build`, `preview`, `electron:build` = `vite build && electron-builder`, `start` = build lalu `electron .`. Paket Electron hanya `main.js`, `electron-preload.js`, `dist/**/*`; ikon menunjuk `dist/assets/icons/favicon.ico`.
- `main.js` memuat `dist/index.html`. `.gitignore`: `dist/`.

## Hal yang HARUS dicek setelah build
1. `npm run build` tanpa error; `dist/` berisi `*.html`, `bundle/`, `src/`, `assets/`, `data/`, `gameplay/`, `tambang-world/`, `sw.js`, `manifest.webmanifest`.
2. `npm run preview`: buka Splash, Lobby, Shop, Profile, Room, Mode, Gameplay (main sampai layar hasil), Tambang, Powerup. Periksa Console: tidak ada 404 atau "Cannot use import statement outside a module".
3. Halaman bermodul yang ikut dibundel Vite: `dadu.html`, `mode.html`, `room.html`, `splash.html` (+ `gameplay.html`, `shop.html`). Pastikan fungsinya sama dengan dev.
4. `file://`: buka `dist/index.html` langsung. Lalu `npm start` (Electron).
5. Service worker: `sw.js` ada di `public/` sehingga ikut ke `dist/`. `tools/gen-preload-manifest.py` masih membaca repo, bukan `dist/` (lihat Fase 7). Setelah menambah media, tetap jalankan generator lalu `git add -A`.

## Risiko yang diketahui
- Rujukan `data/...` yang diimpor sebagai modul dari HTML (`room-dice-art.js`) kini diproses Vite; bila gagal, jadikan skrip klasik atau tambahkan ke `copy-src`.
- Peringatan Vite "can't be bundled without type=module" untuk skrip klasik itu normal.
- Bila `dist/` besar (aset ±40 MB), itu wajar: `public/` disalin penuh.

## Fase 7 (usulan)
Generator manifest dan `sw.js` membaca `dist/`; naikkan `VERSION`; uji pembaruan SW dari versi lama; perbaiki `.github/workflows/db-migrate.yml` (`assets/js/**` → `src/**`).
