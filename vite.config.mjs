import { defineConfig } from 'vite'

// Fase 1: Vite hanya sebagai dev server. Tidak ada file yang dipindah dan
// build produksi belum dipakai; semua berkas dilayani apa adanya dari root.
//
// Halaman gameplay, powerup, dan shop memetakan "three" lewat
// <script type="importmap">. Vite tidak membaca import map itu, jadi di dev
// specifier yang sama dipetakan ke berkas vendor yang sama lewat alias.
// URL hasilnya identik dengan versi import map, sehingga Three.js tetap
// hanya dimuat satu kali.
export default defineConfig({
  server: { port: 30002, host: true },
  preview: { port: 30002 },
  optimizeDeps: { noDiscovery: true, include: [] },
  resolve: {
    alias: [
      { find: /^three\/addons\//, replacement: '/assets/js/vendor/three-addons/' },
      { find: /^three$/, replacement: '/assets/js/vendor/three.r170.module.min.js' }
    ]
  }
})
