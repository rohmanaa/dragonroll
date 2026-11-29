/* Fase 2 migrasi Vite: aset statis (assets/images|audio|fonts|icons, data/, sw.js,
   manifest.webmanifest, dsb) pindah ke public/. Tes lama membaca jalur lama lewat fs.
   Shim ini mengalihkan pembacaan fs di bawah root repo ke public/ bila berkas tidak
   ada di jalur lama, sehingga isi dan logika tes tidak perlu diubah. URL di dalam
   HTML tetap sama (public/ dilayani di akar), jadi string URL tidak ikut berubah. */
'use strict';
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const PUBLIC = path.join(ROOT, 'public');
const realExists = fs.existsSync;
const MOVED = /^(data(\/|$)|gameplay\/assets(\/|$)|tambang-world\/(fonts|images)(\/|$)|assets\/(images|audio|fonts|icons)(\/|$)|assets\/(media-hash|preload-manifest)\.json$|sw\.js$|manifest\.webmanifest$)/;

/* Fase 3b: services/stores/constants keluar dari assets/js. Tes yang merakit jalur dari
   prefix 'assets/js/' + nama berkas tetap menemukan berkasnya di lokasi baru. */
/* Fase 3d: sisa assets/js pindah ke src/ (tabel sama dengan tools/migrasi/fase-3d.py). */
const ROOT_JS = {
  core: 'boot-guard|frame-guard|landscape|preloader|pwa|electron-preload|room-modal-bridge',
  systems: 'game-integration|hearts-gate|item-mats|room-flow',
  renderers: 'mob-view|floating-island|podium-fx|splash-fx',
  services: 'auth',
  stores: 'item-catalog|player-data|inventory-bridge',
};
function movedJs(rel) {
  /* Fase 5: gameplay/ dan tambang-world/ (kode) pindah ke src/ */
  let g = /^((?:gameplay|tambang-world)\/(?:js|css)(?:\/.*)?)$/.exec(rel); if (g) return 'src/' + g[1];
  if (rel === 'src/tambang-world/tambang-README.md') return 'src/tambang-world/tambang-README.md';
  let m = /^assets\/js\/services\/(.+)$/.exec(rel); if (m) return 'src/services/' + m[1];
  m = /^assets\/js\/data\/(.+)$/.exec(rel); if (m) return 'src/shared/constants/' + m[1];
  m = /^assets\/js\/((?:core|systems|renderers|multiplayer|vendor)(?:\/.*)?)$/.exec(rel); if (m) return 'src/' + m[1];
  m = /^assets\/js\/([a-z0-9-]+)\.js$/.exec(rel);
  if (m) for (const dir of Object.keys(ROOT_JS)) if (ROOT_JS[dir].split('|').indexOf(m[1]) !== -1) return 'src/' + dir + '/' + m[1] + '.js';
  return null;
}

function remap(p) {
  if (typeof p !== 'string') return p;
  const abs = path.resolve(p);
  if (abs !== ROOT && !abs.startsWith(ROOT + path.sep)) return p;
  const rel = path.relative(ROOT, abs).split(path.sep).join('/');
  const mj = movedJs(rel);
  if (mj) return realExists(abs) ? p : path.join(ROOT, mj);
  if (!MOVED.test(rel)) return p;
  const moved = path.join(PUBLIC, rel);
  return realExists(abs) ? p : moved;
}

['readFileSync', 'existsSync', 'readdirSync', 'statSync', 'lstatSync'].forEach(function (name) {
  const orig = fs[name];
  fs[name] = function (p) {
    const args = Array.prototype.slice.call(arguments);
    args[0] = remap(p);
    return orig.apply(fs, args);
  };
});

/* require() juga mengikuti jalur lama (mis. require('../data/inventory/power/index.js')). */
const Module = require('module');
const origResolve = Module._resolveFilename;
Module._resolveFilename = function (request, parent) {
  if (typeof request === 'string' && (request.startsWith('.') || path.isAbsolute(request))) {
    const base = parent && parent.filename ? path.dirname(parent.filename) : process.cwd();
    const abs = path.resolve(base, request);
    const mapped = remap(abs);
    if (mapped !== abs) {
      const args = Array.prototype.slice.call(arguments);
      args[0] = mapped;
      return origResolve.apply(this, args);
    }
  }
  return origResolve.apply(this, arguments);
};

/* Proses anak (spawn node ...) mewarisi shim yang sama. */
const self = __filename;
const opt = process.env.NODE_OPTIONS || '';
if (opt.indexOf(self) === -1) process.env.NODE_OPTIONS = (opt + ' --require ' + JSON.stringify(self)).trim();
