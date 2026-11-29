# Fase 3d: sisa `assets/js` -> `src/`

Skrip yang bisa diulang: `python3 tools/migrasi/fase-3d.py`. 87 berkas dipindah dengan `git mv`; `assets/js` kosong.

| Lama | Baru |
| --- | --- |
| `assets/js/{core,systems,renderers,multiplayer,vendor}/` | `src/<sama>/` |
| `boot-guard`, `frame-guard`, `landscape`, `preloader`, `pwa`, `electron-preload`, `room-modal-bridge` | `src/core/` |
| `game-integration`, `hearts-gate`, `item-mats`, `room-flow` | `src/systems/` |
| `mob-view`, `floating-island`, `podium-fx`, `splash-fx` | `src/renderers/` |
| `auth` | `src/services/` |

Pembagian skrip root di atas ditetapkan di fase ini (rencana awal tidak merincinya).

## Rujukan yang ditulis ulang
- Literal relatif, URL (HTML, import map, `sw.js`, `vite.config.mjs`, tes), jalur terpisah, dan alat di `tools/`.
- `tests/_public-shim.js` memetakan jalur lama `assets/js/...` ke lokasi baru.
- BELUM: `.github/workflows/db-migrate.yml` masih memantau `assets/js/**` (4 baris, termasuk komentar); ganti manual menjadi `src/**` (token yang dipakai tidak punya scope `workflow`).
- `tools/wallet/gen-item-seed.js` diarahkan ke `src/stores/item-catalog.js` (rusak sejak Fase 3b).
- Komentar di `supabase/` yang menyebut jalur lama sengaja tidak diubah (migrasi tidak boleh berubah).

## Belum dipindah
`gameplay/`, `tambang-world/`, `public/data/` (direncanakan terakhir).
