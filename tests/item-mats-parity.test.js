/* Harga bahan klien (src/systems/item-mats.js) harus sama dengan migrasi server 202611530001_item_mats.sql. */
const assert = require('assert'), fs = require('fs'), path = require('path');
const M = require('../src/systems/item-mats.js');
const sql = fs.readFileSync(path.join(__dirname, '../supabase/migrations/202611530001_item_mats.sql'), 'utf8');
const rows = {}; let m; const rx = /\('([a-z]+\.[a-z0-9]+)',\s*'(\{[^}]*\})'::jsonb\)/g;
while ((m = rx.exec(sql))) rows[m[1]] = JSON.parse(m[2]);
assert.deepStrictEqual(rows, M.MAP, 'daftar bahan klien != migrasi');
Object.keys(M.MAP).forEach((id) => Object.keys(M.MAP[id]).forEach((k) => { assert(M.NAME[k] && M.ICON[k], 'bahan tak dikenal: ' + k); assert(M.MAP[id][k] > 0); }));
assert.deepStrictEqual(M.missing('dice.emas', { gold: 3 }), { gold: 5 });
assert.deepStrictEqual(M.missing('dice.emas', { gold: 8 }), {});
assert.deepStrictEqual(M.missing('dice.copper', {}), {});
console.log('ok - item-mats: klien = migrasi, missing() benar');
