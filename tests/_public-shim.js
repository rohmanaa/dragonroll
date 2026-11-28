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
const MOVED = /^(data(\/|$)|assets\/(images|audio|fonts|icons)(\/|$)|assets\/(media-hash|preload-manifest)\.json$|sw\.js$|manifest\.webmanifest$)/;

function remap(p) {
  if (typeof p !== 'string') return p;
  const abs = path.resolve(p);
  if (abs !== ROOT && !abs.startsWith(ROOT + path.sep)) return p;
  const rel = path.relative(ROOT, abs).split(path.sep).join('/');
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
