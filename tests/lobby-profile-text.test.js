const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const rd = f => fs.readFileSync(path.join(__dirname, '..', f), 'utf8');
const html = rd('pages/lobby.html'), js = rd('data/lobby/js/lobby.js'), css = rd('src/styles/pages/lobby.css');

/* profil HUD: tanpa bar & tanpa shield; hanya teks "Lev N" + "xp/xpMax" */
assert.match(html, /id="ht-lev"/); assert.match(html, /id="ht-xp"/);
assert.doesNotMatch(html, /id="lvbar"|id="lvfill"|id="lvl"|id="lvnum"/, 'bar progres & shield level sudah dibuang');
assert.doesNotMatch(css, /#lvbar|#lvfill|#lvl\b/, 'CSS bar/shield level sudah dibuang');
assert.match(js, /textContent='Lev '\+i\.level/, 'teks level "Lev N"');
assert.match(js, /textContent=i\.xpIn\+'\/'\+i\.xpMax/, 'teks XP saat ini/maks');
assert.doesNotMatch(js, /\$\('#lvnum'\)|#lvfill|#lvbar/, 'JS tidak lagi mengisi bar/shield');
console.log('ok - lobby profile: hanya "Lev N" + xp/max, tanpa bar');
