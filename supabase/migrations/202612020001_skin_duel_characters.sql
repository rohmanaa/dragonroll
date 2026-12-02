-- Katalog server: dua karakter duel PVP baru (skin.shuri = pemanah, skin.rajablok = ksatria bermahkota).
-- Sumber harga tetap katalog klien (src/stores/item-catalog.js); seed di 202611110002_wallet_b2_server.sql sudah diperbarui lewat
--   tools/wallet/gen-item-seed.js, TAPI database yang migrasi lamanya sudah pernah dijalankan tidak ikut berubah -> file ini yang menyisipkannya.
-- Aman dijalankan berulang (upsert). Tidak menyentuh inventori, dompet, atau data pemain.
-- Harga 700 koin (sama dengan Enderman); beli lewat buy_item seperti skin lain. Ubah harga di item-catalog.js, jalankan gen-item-seed.js --write,
-- lalu terapkan ulang file ini bila perlu.
insert into public.item_catalog(id, kind, price_coins, price_gems, starter, stackable) values
  ('skin.rajablok', 'skin', 700, null, false, false),
  ('skin.shuri', 'skin', 700, null, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, price_gems = excluded.price_gems, starter = excluded.starter, stackable = excluded.stackable;
