# Fase 1: Vite sebagai dev server (tanpa memindah berkas)

Perubahan: `vite@8.3.8` (versi dipin, rilis 11 Nov 2026), `vite.config.mjs`, skrip `npm run dev` dan `npm run preview`. Tidak ada berkas game yang dipindah atau diubah.

Jalankan: `npm install` lalu `npm run dev` (http://localhost:30002). Perlu Node 20.19+ atau 22.12+. `npx http-server -p 30002` tetap bisa dipakai.

## Hasil uji otomatis (3208 berkas terlacak di luar tests/docs/tools/supabase)
- Semua dilayani HTTP 200; tidak ada 404 atau 500.
- 2766 berkas identik byte per byte. Sisanya hanya berbeda karena Vite: sourcemap inline, path `import` relatif dituliskan absolut, dan `@import` CSS digabung. Tujuan dan urutannya sama.
- Tes: 117 lulus, 4 merah yang sama dengan baseline Fase 0.

## Masalah yang ditemukan dan solusinya
- Halaman gameplay, powerup, dan shop memetakan `three` lewat `<script type="importmap">`. Vite tidak membaca import map, sehingga 10 berkas (power-3d dan three-addons) mengembalikan HTTP 500. Solusi: alias di `vite.config.mjs` ke berkas vendor yang sama; URL hasilnya identik dengan import map, jadi Three.js tetap dimuat sekali.
- `vercel.json` rewrites (`/:t/:page/:id`) tidak berlaku di dev server; alamat langsung ke `play.html?go=...` tetap bisa dipakai. Ini ditangani di fase rilis.

## Belum diuji (perlu dijalankan manual di browser)
Alur utama di bagian 8 docs: splash, login, pindah halaman, gameplay 3D, powerup, suara, PWA.
