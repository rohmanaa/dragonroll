# Fase 3a: `assets/css` -> `src/styles`, `assets/components` -> `src/components`

Skrip yang bisa diulang: `python3 tools/migrasi/fase-3a.py` (git mv, tulis ulang rujukan; isi logika tidak diubah).

## Yang berubah
- 82 berkas dipindah dengan `git mv` (41 css, 41 komponen); struktur subfolder dipertahankan.
- `url()` dan `@import` relatif di 10 berkas CSS dihitung ulang (mis. `../images/x` menjadi `../../assets/images/x`).
- Rujukan literal `assets/css/...` dan `assets/components/...` diganti di html, js, css, tes, dan `public/sw.js` (101 berkas).
- `assets/js/systems/game-dialog.js` memuat CSS lewat jalur relatif terhadap skripnya; tiga jalur dan jalur cadangannya disesuaikan.
- `tools/gen-preload-manifest.py` kini ikut memindai `src/`; `preload-manifest.json` dibuat ulang (kuncinya URL baru; ukuran 11 berkas yang usang ikut segar).
- Tes: pola regex (`assets\/css`) dan jalur terpisah (`'assets', 'css'`) disesuaikan; `no-cdn` menyesuaikan pola `url(../../assets/fonts/...)`.

## Hasil uji
- Tes: 117 lulus, 4 merah yang sama dengan baseline.
- Vite dev server: semua `src`/`href` di HTML ter-resolve (0 hilang); 117 `url()`/`@import` CSS ter-resolve (0 hilang); tidak ada rujukan lama tersisa di kode.
- `mapping.json` (catatan pemindahan lama) sengaja tidak diubah.

## Catatan
- `VERSION` service worker belum dinaikkan (tes `ui-component-consistency` menguncinya ke v609). Naikkan bersama tes itu di Fase 6, sebelum rilis.
- Docs lama di `docs/`, `audit/`, `referensi/`, dan `*.md` masih menyebut jalur lama; diperbarui di fase rilis.
