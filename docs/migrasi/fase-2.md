# Fase 2: Aset statis ke `public/`

Dipindah dengan `git mv` (riwayat dan isi berkas tidak berubah, 870 berkas):
- `assets/images`, `assets/audio`, `assets/fonts`, `assets/icons` -> `public/assets/...`
- `assets/media-hash.json`, `assets/preload-manifest.json` -> `public/assets/...`
- `data/` -> `public/data/`
- `sw.js`, `manifest.webmanifest` -> `public/`

URL tidak berubah: `public/` dilayani di akar situs, jadi `/assets/images/x.webp`, `/data/...`, `/sw.js` tetap sama. `assets/css`, `assets/js`, `assets/components` belum disentuh (Fase 3).

## Hasil uji
- Vite dev server: 3208 berkas terlacak dilayani HTTP 200; berkas biner identik byte per byte. Semua `src`/`href` di HTML ter-resolve (0 yang hilang).
- Tes: 117 lulus, 4 merah yang sama dengan baseline.

## Penyesuaian
- `tests/_public-shim.js`: mengalihkan `fs`, `require()`, dan proses anak ke `public/` bila jalur lama tidak ada. 50 tes diberi satu baris `require('./_public-shim');` di paling atas; logika tes tidak diubah.
- `tools/gen-preload-manifest.py`: membaca jalur `public/...` sebagai URL tanpa awalan `public/` dan menulis keluaran ke `public/assets/`.
- `tests/sw-incremental-media.test.js` dan `tests/dice-registry-parity.test.js`: disesuaikan karena membaca jalur berkas lewat `git`.
- `public/assets/preload-manifest.json` sengaja tidak dibuat ulang (isi asli dipertahankan). Isinya sudah usang sejak sebelum migrasi: ukuran 11 berkas css/js tidak sama dengan berkas sekarang. Perlu `python3 tools/gen-preload-manifest.py` di fase PWA (Fase 6).

## Yang berubah untuk cara menjalankan
`npx http-server` tidak lagi cukup; pakai `npm run dev`. Electron dan Vercel statis belum memuat aset sampai Fase 6/7 (lihat `howtorun.txt`).

## Catatan untuk fase berikutnya
- `room.html` memuat `data/inventory/dice/_shared/js/room-dice-art.js` sebagai `<script type="module">` dari `public/`. Di dev tetap jalan, tetapi `vite build` tidak boleh membundel berkas dari `public/`; pindahkan ke `src/` atau jadikan skrip klasik di Fase 5/6.
- Jalur `public/` di `sw.js` (`CORE`) sudah benar karena berupa URL; tidak perlu diubah.
