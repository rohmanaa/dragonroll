# Perbaikan Vite dev + merge main (sebelum Fase 3d)

- `main` (71151ebb) digabung ke `vite-migrasi`. `item-mats.css` di `src/styles/`, `item-icon` di `src/components/`; rujukannya disesuaikan.
  `assets/js/item-mats.js` masih di tempat asal (ikut Fase 3d).
- `vite.config.mjs`: plugin `raw-classic-scripts` melayani skrip klasik apa adanya. Tanpa ini Vite menyisipkan `import`
  ke berkas yang memakai `import()` sehingga shell SPA gagal.
- `resource-bar.js`: jalur ikon Emerald/Coin diperbaiki (rusak sejak Fase 3a). Dev server Vite membalas 200 (HTML)
  untuk berkas yang tidak ada, jadi pengecekan "ter-resolve" perlu memeriksa content-type.
- Modul inline `mode.html` / `room.html` dipindah ke `src/pages/mp-boot-*.js`; dilewati spa-host seperti sebelumnya.

Catatan: build produksi Vite (`vite build`) belum dipakai dan tidak diuji.
