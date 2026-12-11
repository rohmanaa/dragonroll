#!/usr/bin/env node
/* build-www.mjs — susun bundel web untuk aplikasi Android (Capacitor) ke folder www/.
   Sumber kebenaran = daftar berkas git (terlacak + baru yang tidak di-ignore), bukan isi folder: node_modules, referensi, hasil build dll. tidak ikut.
   Dikecualikan dari bundel native: folder non-runtime (referensi, doc(s), tests, tools, supabase, .github, android, www, release),
   berkas PWA (sw.js, manifest.webmanifest, media-hash.json: aset sudah ada di dalam APK, pembaruan lewat Play Store),
   berkas Electron/Vercel/npm dan dokumen (*.md, *.txt).
   Pakai:  node tools/build-www.mjs [--out www] [--check]     --check = hanya hitung & validasi, tidak menyalin. */
import { execFileSync } from 'node:child_process';
import { mkdirSync, copyFileSync, rmSync, existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, resolve, posix } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const EXCLUDE_DIRS = new Set(['referensi', 'doc', 'docs', 'tests', 'tools', 'supabase', '.github', 'android', 'ios', 'www', 'release', 'dist', 'resources', 'node_modules']);
const EXCLUDE_ROOT_FILES = new Set(['sw.js', 'manifest.webmanifest', 'main.js', 'electron-preload.js', 'vercel.json', 'package.json', 'package-lock.json', 'mapping.json',
  'capacitor.config.json', 'capacitor.config.ts', '.gitignore', '.gitattributes']);
const EXCLUDE_NAMES = /(^|\/)(\.gitkeep|preview\.html|readme\.(md|txt))$/i;
const EXCLUDE_EXACT = new Set(['assets/media-hash.json', 'assets/preload-manifest.json']);   // khusus service worker / preloader PWA
const EXCLUDE_EXT = /\.(md|txt)$/i;

export function includes(path) {
  const p = path.replace(/\\/g, '/');
  const top = p.split('/')[0];
  if (p.includes('/') && EXCLUDE_DIRS.has(top)) return false;
  if (!p.includes('/') && (EXCLUDE_ROOT_FILES.has(p) || EXCLUDE_EXT.test(p))) return false;
  if (EXCLUDE_EXACT.has(p) || EXCLUDE_NAMES.test(p)) return false;
  if (p.includes('/') && EXCLUDE_EXT.test(p) && /\/(readme|notes?)\./i.test(p)) return false;
  return true;
}

export function listFiles(root = ROOT) {
  /* -co --exclude-standard: berkas terlacak + berkas BARU yang belum di-add (tetap menghormati .gitignore) — lokal tak perlu git add dulu; di CI sama dengan checkout */
  const out = execFileSync('git', ['ls-files', '-z', '-co', '--exclude-standard'], { cwd: root, maxBuffer: 1 << 28 }).toString('utf8').split('\0').filter(Boolean);
  return [...new Set(out)].filter(includes).filter(f => existsSync(join(root, f)));
}

/* Rujukan lokal di HTML (src/href) yang tidak ada di bundel -> daftar peringatan (mis. berkas baru yang lupa dilacak git) */
export function missingRefs(files, root = ROOT) {
  const set = new Set(files), miss = [];
  for (const f of files.filter(x => x.endsWith('.html'))) {
    const html = readFileSync(join(root, f), 'utf8');
    const base = /<base[^>]+href="([^"]*)"/i.exec(html);
    const baseDir = base ? posix.normalize(posix.join(posix.dirname(f), base[1])) : posix.dirname(f);
    for (const m of html.matchAll(/\b(?:src|href)="([^"#?]+)(?:[?#][^"]*)?"/gi)) {
      const u = m[1];
      if (/^(https?:|data:|mailto:|javascript:|\/\/|blob:)/i.test(u)) continue;
      const target = u.startsWith('/') ? u.slice(1) : posix.normalize(posix.join(baseDir, u));
      if (/\.(html|js|css|png|webp|jpe?g|svg|mp3|ogg|woff2?|json|glb)$/i.test(target) && !set.has(target)) miss.push(f + ' -> ' + target);
    }
  }
  return miss;
}

function main() {
  const args = process.argv.slice(2), check = args.includes('--check');
  const oi = args.indexOf('--out'), out = resolve(ROOT, oi >= 0 ? args[oi + 1] : 'www');
  const files = listFiles();
  let bytes = 0;
  for (const f of files) bytes += statSync(join(ROOT, f)).size;
  const miss = missingRefs(files);
  if (!check) {
    rmSync(out, { recursive: true, force: true });
    for (const f of files) { const to = join(out, f); mkdirSync(dirname(to), { recursive: true }); copyFileSync(join(ROOT, f), to); }
  }
  console.log(`[build-www] ${files.length} berkas, ${(bytes / 1048576).toFixed(1)} MB${check ? ' (check saja)' : ' -> ' + out}`);
  if (miss.length) { console.warn('[build-www] RUJUKAN TIDAK DITEMUKAN di bundel:\n  ' + miss.join('\n  ')); process.exitCode = 2; }
  if (!files.includes('play.html') || !files.includes('index.html')) { console.error('[build-www] play.html / index.html tidak ada'); process.exitCode = 1; }
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main();
