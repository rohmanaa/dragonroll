require('./_public-shim');
const assert = require('assert');
const fs = require('fs');
const PG = require("./_page");
const path = require('path');
const root = path.join(__dirname, '..');
const html = PG.readFileSync(path.join(root, 'leaderboard.html'), 'utf8');
const css = PG.readFileSync(path.join(root, 'src/pages/leaderboard/leaderboard.css'), 'utf8');

assert.ok(css.includes('banner-judul-nila-polos.webp'));
assert.ok(!css.includes('pita-sudut-nila.webp'));
assert.ok(css.includes('margin-top:4px'));
assert.ok(!css.includes('.pd.p1 .ps{bottom:'));
assert.ok(html.includes('fmt(p.score)'));
assert.ok(!html.includes('id="home"'), 'redundant Home button must not overlap the coin balance');
assert.ok(!html.includes("$('#home').addEventListener"), 'leaderboard has no duplicate Home navigation');
assert.ok(html.includes('id="cur-co"') && html.includes('data-rbar="coin"'))   // ikon koin dibangun komponen resource-bar;

const frameFx = html.indexOf('data/inventory/frame/_shared/js/frame-fx.js');
const frameAvatar = html.indexOf('data/inventory/frame/_shared/js/frame-avatar.js');
assert.ok(frameFx >= 0 && frameFx < frameAvatar, 'FrameFX must load before FrameAvatar');
console.log('ok - leaderboard banners, scores, and animated frames');
