/* UT.Pages: ID halaman tetap 'x.html', URL fisik di pages/. index.html & play.html di root. */
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const P = require('../src/core/pages.js');

assert.strictEqual(P.url('lobby.html'), 'pages/lobby.html');
assert.strictEqual(P.url('room.html?mode=vsc&x=1#a'), 'pages/room.html?mode=vsc&x=1#a');
assert.strictEqual(P.url('play.html?go=lobby.html'), 'play.html?go=lobby.html');
assert.strictEqual(P.url('index.html'), 'index.html');
assert.strictEqual(P.url('pages/lobby.html'), 'pages/lobby.html');            // idempoten
assert.strictEqual(P.url('https://x.y/lobby.html'), 'https://x.y/lobby.html');
assert.strictEqual(P.id('pages/lobby.html?a=1'), 'lobby.html');

// hanya index.html & play.html di root; sisanya di pages/ dan memakai <base href="../">
const rootHtml = fs.readdirSync(root).filter(f => f.endsWith('.html')).sort();
assert.deepStrictEqual(rootHtml, ['index.html', 'play.html']);
const pages = fs.readdirSync(path.join(root, 'pages')).filter(f => f.endsWith('.html'));
assert.ok(pages.length >= 22);
pages.forEach(f => {
  const s = fs.readFileSync(path.join(root, 'pages', f), 'utf8');
  assert.ok(/<head[^>]*>\s*<base href="\.\.\/">\s*<script src="src\/core\/pages\.js"><\/script>/.test(s), f + ': <base href="../"> + pages.js harus pertama di <head>');
});
console.log('ok - pages-resolver');
