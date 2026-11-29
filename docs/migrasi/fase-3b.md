# Fase 3b: services, stores, constants keluar dari `assets/js`

Skrip yang bisa diulang: `python3 tools/migrasi/fase-3b.py`.

| Dari | Ke |
| --- | --- |
| `assets/js/services/*` (6 berkas) | `src/services/*` |
| `assets/js/player-data.js`, `item-catalog.js`, `inventory-bridge.js` | `src/stores/` |
| `assets/js/data/*` (achievement-data, quest-data) | `src/shared/constants/*` |

11 berkas dipindah dengan `git mv` (rename 100%, isi tidak berubah).

## Rujukan yang ditulis ulang
- Literal relatif (`'./x'`, `'../multiplayer/client.js'`) di 15 berkas JS dihitung ulang dari lokasi baru pemuatnya.
- Literal URL (`assets/js/...`, termasuk bentuk regex-escaped `assets\/js\/x\.js` di tes) diganti di 49 berkas html, js, json, dan tes.
- `tools/blocky-character/template.js`, `tools/gen-thumbs.html`, `tools/wallet/gen-item-seed.js` disesuaikan (generator memeriksa kesamaan dengan template).
- `preload-manifest.json` dibuat ulang.

## Tes
- 117 lulus, 4 merah yang sama dengan baseline.
- `tests/_public-shim.js` kini juga memetakan jalur lama `assets/js/{item-catalog,player-data,inventory-bridge}.js`, `services/`, `data/` ke lokasi baru untuk tes yang merakit jalur dari prefix + nama berkas; 18 tes diberi satu baris `require('./_public-shim');`.
- Dua regex tes dengan alternasi (`item-registry|session)|item-catalog`) disesuaikan; `dice-registry-parity` kini menerima pindah murni (R100) untuk `player-data.js` yang "dibekukan".

## Verifikasi di Vite dev server
Semua `src`/`href` HTML ter-resolve; 0 literal relatif JS yang hilang; 0 literal `src/services|stores|shared/...` tanpa berkasnya.

## Catatan untuk fase build
Vite memberi peringatan `import(new URL('assets/js/renderers/dice-kit/...', baseURI))` di `gameplay/js/dice-throw.js` (tidak bisa dianalisis). Aman di dev; ditangani di Fase 5/6.
