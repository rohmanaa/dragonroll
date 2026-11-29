const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

/* Pindah halaman di shell SPA: view tertahan (.pending, opacity 0 tetapi layout tetap) sampai gambar siap
   (batas SETTLE_CAP), preload mendekode & memegang gambar. Menggantikan tes lama untuk tirai #ov (sudah dihapus). */
const root = path.join(__dirname, '..');
const host = fs.readFileSync(path.join(root, 'src/core/spa-host.js'), 'utf8');
const css = fs.readFileSync(path.join(root, 'src/styles/pages/play.css'), 'utf8');

assert.match(host, /SETTLE_CAP\s*=\s*\d+/, 'penantian gambar punya batas waktu');
assert.match(host, /function hold\(on\)[\s\S]*?classList[\s\S]*?'pending'/, 'view bisa ditahan lewat kelas pending');
assert.match(host, /hold\(true\);\s*showView\(true\)/, 'tujuan langsung ditahan saat masuk');
assert.match(host, /settle\(\)\.then\(function \(\) \{ if \(id === navId\) hold\(false\)/, 'view dibuka setelah settle, hanya bila masih navigasi yang sama');
assert.match(host, /function teardown[\s\S]*?hold\(false\)/, 'teardown melepas tahanan');
assert.match(host, /Promise\.race\(/, 'settle dibatasi balapan dengan batas waktu: gambar macet tidak menahan view selamanya');
assert.match(host, /function retain\(/, 'preload memegang gambar yang sudah didekode');
assert.match(css, /#view\.pending\{opacity:0;pointer-events:none;transition:none\}/, 'view tertahan tidak terlihat dan tidak bisa diklik');

console.log('ok - pindah halaman: view tertahan sampai gambar siap (dibatasi waktu), tanpa tirai loading');
