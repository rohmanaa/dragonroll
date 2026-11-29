import { defineConfig } from 'vite'
import { readFileSync, statSync, cpSync, readdirSync } from 'node:fs'
import { join, normalize, sep, resolve } from 'node:path'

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

// Fase 6: build produksi (MPA) ke dist/.
// - Semua halaman HTML di root menjadi entri. `base: './'` supaya dist/ bisa dibuka
//   lewat file:// (Electron) maupun hosting statis/PWA.
// - Skrip klasik (<script src>) tidak dibundel Vite dan tidak disalin otomatis, jadi
//   plugin `copy-src` menyalin src/ apa adanya ke dist/src (URL `src/...` tetap sama).
//   Berkas di public/ (assets, data, gameplay, tambang-world, sw.js, manifest) disalin Vite.
// - assetsDir 'bundle': nama default 'assets' bentrok dengan public/assets.
// - "three" ditandai external pada build: pelayan <script type="importmap"> di
//   gameplay/powerup/shop yang memetakannya, jadi Three.js tetap satu instans.
//   Pada dev, alias di bawah menjaga hal yang sama.
const root = process.cwd()
const pages = Object.fromEntries(
  readdirSync(root).filter(f => f.endsWith('.html')).map(f => [f.slice(0, -5), resolve(root, f)])
)

const copySrc = {
  name: 'copy-src',
  apply: 'build',
  closeBundle() {
    cpSync(join(root, 'src'), join(root, 'dist', 'src'), { recursive: true })
  }
}

export default defineConfig(({ command }) => ({
  plugins: [rawClassicScripts, copySrc],
  base: './',
  server: { port: 30002, host: true },
  preview: { port: 30002 },
  optimizeDeps: { noDiscovery: true, include: [] },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    assetsDir: 'bundle',
    rollupOptions: {
      input: pages,
      external: [/^three(\/|$)/]
    }
  },
  resolve: {
    alias: command === 'serve' ? [
      { find: /^three\/addons\//, replacement: '/src/vendor/three-addons/' },
      { find: /^three$/, replacement: '/src/vendor/three.r170.module.min.js' }
    ] : []
  }
}))
