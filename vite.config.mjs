import { defineConfig } from 'vite'
import { readFileSync, statSync } from 'node:fs'
import { join, normalize, sep } from 'node:path'

// Skrip klasik harus dilayani apa adanya: Vite menyisipkan `import` ke berkas
// yang memakai import() dinamis, sehingga <script> biasa gagal dijalankan
// ("Cannot use import statement outside a module"). Berkas yang punya import /
// export statis (ES module) tetap diproses Vite.
const rawClassicScripts = {
  name: 'raw-classic-scripts',
  apply: 'serve',
  configureServer(server) {
    const root = server.config.root
    server.middlewares.use((req, res, next) => {
      let path
      try { path = decodeURIComponent(req.url.split('?')[0]) } catch { return next() }
      if (!path.endsWith('.js') || path.startsWith('/@') || path.startsWith('/node_modules/')) return next()
      for (const base of [root, join(root, 'public')]) {
        const file = normalize(join(base, path))
        if (!file.startsWith(normalize(base + sep))) continue
        let code
        try { if (!statSync(file).isFile()) continue; code = readFileSync(file, 'utf8') } catch { continue }
        if (/^\s*(import\s*[\w{*'"]|export[\s{*])/m.test(code)) return next()
        res.setHeader('Content-Type', 'text/javascript; charset=utf-8')
        res.setHeader('Cache-Control', 'no-cache')
        return res.end(code)
      }
      next()
    })
  }
}

// Fase 1: Vite hanya sebagai dev server. Tidak ada file yang dipindah dan
// build produksi belum dipakai; semua berkas dilayani apa adanya dari root.
//
// Halaman gameplay, powerup, dan shop memetakan "three" lewat
// <script type="importmap">. Vite tidak membaca import map itu, jadi di dev
// specifier yang sama dipetakan ke berkas vendor yang sama lewat alias.
// URL hasilnya identik dengan versi import map, sehingga Three.js tetap
// hanya dimuat satu kali.
export default defineConfig({
  plugins: [rawClassicScripts],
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
