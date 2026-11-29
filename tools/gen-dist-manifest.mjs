// Fase 7 (a): tambahkan dist/bundle/* (nama ber-hash dari Vite) ke dist/assets/preload-manifest.json.
// Langkah terakhir `npm run build`. Node murni supaya build di Vercel tidak butuh Python.
// Manifest sumber di public/assets/ tidak disentuh; yang diubah hanya salinan di dist/.
import { readFileSync, writeFileSync, readdirSync, statSync, existsSync } from 'node:fs'
import { join, extname, relative, sep } from 'node:path'

const dist = process.argv[2] || 'dist'
const bundle = join(dist, 'bundle')
const manifestPath = join(dist, 'assets', 'preload-manifest.json')
if (!existsSync(bundle) || !existsSync(manifestPath)) {
  console.error('dist belum ada: jalankan vite build dulu (' + dist + ')')
  process.exit(1)
}
// sama dengan EXT di tools/gen-preload-manifest.py
const EXT = new Set(['.png', '.webp', '.jpg', '.jpeg', '.gif', '.svg', '.mp3', '.ogg', '.wav', '.js', '.css', '.woff', '.woff2', '.webm', '.glb', '.gltf', '.bin', '.ktx2'])
const walk = d => readdirSync(d).flatMap(n => { const p = join(d, n); return statSync(p).isDirectory() ? walk(p) : [p] })

const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'))
let added = 0
for (const f of walk(bundle)) {
  if (!EXT.has(extname(f).toLowerCase()) || f.includes('.old.')) continue
  manifest[relative(dist, f).split(sep).join('/')] = statSync(f).size
  added++
}
const sorted = Object.fromEntries(Object.entries(manifest).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0)))
writeFileSync(manifestPath, JSON.stringify(sorted))
console.log('dist: ' + added + ' berkas bundle/ ditambahkan ke ' + manifestPath)
