-- Set PVP karakter duel: Raja Blok (40 kemenangan) & Shuri (30 kemenangan) — masing-masing 10 bagian (wajah, rambut, baju, celana, sepatu, mahkota/ikat kepala, zirah/rompi, bahu, jubah/quiver, pedang/busur).
-- Terapkan SETELAH 202611350001_pvp_knight_gear.sql (butuh pvp_unlocks, claim_pvp_unlocks, _appearance_normalize yang mewajibkan kepemilikan wajah/rambut katalog).
-- Aman diulang (upsert). Tidak mengubah fungsi: claim_pvp_unlocks sudah generik (membaca aturan dari pvp_unlocks, maks 40 id per klaim; satu set = 10 id).
--   * 20 item gear di item_catalog: tidak dijual (price_coins null), bukan starter; dibuka HANYA lewat claim_pvp_unlocks setelah pvp_wins server >= min_wins.
--   * Angka min_wins HARUS sama dengan unlock.wins di src/stores/item-catalog.js (PVP_SETS); di klien itu hanya info tampilan.
--   * Seed harga/gender di migrasi lama diperbarui lewat tools/wallet/gen-item-seed.js, tetapi database yang migrasinya sudah pernah dijalankan
--     tidak ikut berubah -> file ini yang menyisipkannya.

insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('gear.boots.rajablok', 'gear', null, false, false),
  ('gear.boots.shuri', 'gear', null, false, false),
  ('gear.cape.rajablok', 'gear', null, false, false),
  ('gear.cape.shuri', 'gear', null, false, false),
  ('gear.chest.rajablok', 'gear', null, false, false),
  ('gear.chest.shuri', 'gear', null, false, false),
  ('gear.eyes.rajablok', 'gear', null, false, false),
  ('gear.eyes.shuri', 'gear', null, false, false),
  ('gear.hair.rajablok', 'gear', null, false, false),
  ('gear.hair.shuri', 'gear', null, false, false),
  ('gear.helm.rajablok', 'gear', null, false, false),
  ('gear.helm.shuri', 'gear', null, false, false),
  ('gear.legs.rajablok', 'gear', null, false, false),
  ('gear.legs.shuri', 'gear', null, false, false),
  ('gear.shoulder.rajablok', 'gear', null, false, false),
  ('gear.shoulder.shuri', 'gear', null, false, false),
  ('gear.top.rajablok', 'gear', null, false, false),
  ('gear.top.shuri', 'gear', null, false, false),
  ('gear.weapon.rajablok', 'gear', null, false, false),
  ('gear.weapon.shuri', 'gear', null, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;

update public.item_catalog set gender = null where id in (select item_id from (values
  ('gear.boots.rajablok'),
  ('gear.boots.shuri'),
  ('gear.cape.rajablok'),
  ('gear.cape.shuri'),
  ('gear.chest.rajablok'),
  ('gear.chest.shuri'),
  ('gear.eyes.rajablok'),
  ('gear.eyes.shuri'),
  ('gear.hair.rajablok'),
  ('gear.hair.shuri'),
  ('gear.helm.rajablok'),
  ('gear.helm.shuri'),
  ('gear.legs.rajablok'),
  ('gear.legs.shuri'),
  ('gear.shoulder.rajablok'),
  ('gear.shoulder.shuri'),
  ('gear.top.rajablok'),
  ('gear.top.shuri'),
  ('gear.weapon.rajablok'),
  ('gear.weapon.shuri')
) as v(item_id));

insert into public.pvp_unlocks(item_id, min_wins) values
  ('gear.boots.rajablok', 40),
  ('gear.boots.shuri', 30),
  ('gear.cape.rajablok', 40),
  ('gear.cape.shuri', 30),
  ('gear.chest.rajablok', 40),
  ('gear.chest.shuri', 30),
  ('gear.eyes.rajablok', 40),
  ('gear.eyes.shuri', 30),
  ('gear.hair.rajablok', 40),
  ('gear.hair.shuri', 30),
  ('gear.helm.rajablok', 40),
  ('gear.helm.shuri', 30),
  ('gear.legs.rajablok', 40),
  ('gear.legs.shuri', 30),
  ('gear.shoulder.rajablok', 40),
  ('gear.shoulder.shuri', 30),
  ('gear.top.rajablok', 40),
  ('gear.top.shuri', 30),
  ('gear.weapon.rajablok', 40),
  ('gear.weapon.shuri', 30)
on conflict (item_id) do update set min_wins = excluded.min_wins;
