# Fase 7: PWA di atas build (`dist/`)

Status: **sebagian**. Langkah yang tidak butuh hasil build sudah dikerjakan; sisanya menunggu `npm run build` berhasil di laptop.

## Sudah
- `.github/workflows/db-migrate.yml`: filter `paths` memakai `src/**` (sebelumnya `assets/js/**`, yang sudah tidak ada). Berlaku untuk `push` dan `pull_request`, juga blok yang dikomentari.

## Sudah (opsi a)
- `tools/gen-dist-manifest.mjs` (Node, tanpa Python) menambahkan `dist/bundle/*` (nama ber-hash; `*.map` dan `.old.` dilewati) ke salinan `dist/assets/preload-manifest.json`. Manifest sumber di `public/` tidak berubah.
- `npm run build` = `vite build && node tools/gen-dist-manifest.mjs dist` (diuji: 50 berkas bundle/ masuk manifest, 130 tes lulus); `electron:build` memakai `npm run build`.
- SW tidak perlu diubah untuk ini: manifest dibaca `src/core/preloader.js` dan `update-service.js` saat jalan, bukan oleh `sw.js`. `VERSION` tidak dinaikkan.

- Electron (`main.js`): `dist/` dilayani lewat skema `app://dragonroll/` (bukan `loadFile`), jadi `<base href="/">` di play/splash/profile tetap benar tanpa mengubah HTML web. SW tidak jalan di sana (`pwa.js` hanya http/https/localhost). **Belum diuji di Electron sungguhan**: cek splash, suara (Range), login/Supabase, dan localStorage tersimpan antar sesi.

- Vercel: `vercel.json` sebelumnya menyajikan root repo (`installCommand: echo skip`, tanpa build). Sekarang `installCommand: ELECTRON_SKIP_BINARY_DOWNLOAD=1 npm ci`, `buildCommand: npm run build`, `outputDirectory: dist`. Rewrite pretty URL tidak berubah. **Cek Preview Deployment dulu** sebelum merge ke `main`.

## Menunggu hasil build
1. Bandingkan isi `dist/` dengan `public/assets/preload-manifest.json`: berkas hasil bundel (`dist/bundle/*.js|css`) bernama berhash dan tidak ada di manifest. SW tetap bisa menyajikannya (diambil saat pertama dipakai), tetapi tidak ikut pra-muat.
2. Putuskan: (a) generator membaca `dist/` setelah build (manifest ikut daftar berhash), atau (b) manifest tetap dari git index dan berkas `bundle/` dipra-muat lewat daftar tambahan. Saya condong ke (a): `tools/gen-preload-manifest.py --dist dist` dijalankan sebagai langkah terakhir `npm run build`.
3. `media-hash.json` tidak berubah (media di `public/` disalin apa adanya); verifikasi hash `dist/` = hash sumber.
4. Naikkan `VERSION` di `public/sw.js`; uji pembaruan dari SW lama di browser yang sudah memasang versi sebelumnya: cache lama dibuang, cache media `ut-media` utuh, tidak ada halaman basi.
5. `tests/sw-incremental-media.test.js` dan tes manifest dijalankan terhadap hasil yang baru.

## Kriteria selesai
SW baru menggantikan SW lama tanpa cache basi; halaman dan aset hasil `vite build` termuat dari cache saat offline setelah kunjungan pertama.
