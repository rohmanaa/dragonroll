/* Ekonomi kayu Tambang: angka klien (tambang-data.js) harus sama dengan migrasi 202611540001. */
const assert = require('assert'), fs = require('fs'), path = require('path');
const sql = fs.readFileSync(path.join(__dirname, '../supabase/migrations/202611540001_tambang_wood_economy.sql'), 'utf8');
const js = fs.readFileSync(path.join(__dirname, '../src/tambang-world/js/tambang-data.js'), 'utf8');
const inv = fs.readFileSync(path.join(__dirname, '../src/pages/inventory/inventory-ore.js'), 'utf8');
const sr = /'wood_ratio',\s*([0-9.]+)/.exec(sql), sp = /'\{sell,wood,wood\}',\s*'([0-9.]+)'/.exec(sql);
assert(sr && sp, 'migrasi tidak memuat wood_ratio / harga jual kayu');
assert(js.includes('const WOOD_RATIO = ' + sr[1]), 'WOOD_RATIO klien != server');
assert(js.includes('wood: { wood: { c: ' + sp[1] + ' } }'), 'harga jual kayu lokal != server');
assert(inv.includes("['wood', 'Kayu', '#8a5a2b', " + sp[1] + ']'), 'harga kayu di inventory-ore != server');
['_tb_unlock_core', '_tb_upgrade_core', '_tb_lift_upgrade_core'].forEach((f) => assert(sql.includes(f), f));
assert(/raise exception 'KAYU_KURANG/.test(sql) && /'kayu-kurang'/.test(sql));
assert(js.includes("'kayu-kurang'"), 'pesan kayu-kurang klien hilang');
console.log('ok - tambang-wood-economy: klien = migrasi');
