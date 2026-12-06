-- Power-up langka hasil Tambang sebelumnya hanya dicatat di tambang_player.powers (tidak bisa dipakai di game).
-- Sekarang tiap power yang jatuh dari sweep juga masuk player_inventory (stok Power-up yang sama dengan Toko),
-- maksimum 999 per jenis. tambang_player.powers tetap jadi catatan "total ditemukan" untuk tampilan Peti Langka.

alter function public.tambang_sweep() rename to _tb_sweep_core;
revoke all on function public._tb_sweep_core() from public, anon, authenticated;

create or replace function public.tambang_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r jsonb; pw text;
begin
  r := public._tb_sweep_core();                 -- gagal/raise -> seluruh transaksi batal
  for pw in select jsonb_array_elements_text(coalesce(r->'swept'->'drop_power', '[]'::jsonb)) loop
    insert into public.player_inventory(user_id, item_id, qty)
      select uid, c.id, 1 from public.item_catalog c where c.id = pw and c.kind = 'powerup'
    on conflict (user_id, item_id) do update set qty = least(public.player_inventory.qty + 1, 999);
  end loop;
  return r;
end $$;

grant execute on function public.tambang_sweep() to authenticated;
