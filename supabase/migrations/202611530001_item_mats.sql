-- 202611530001_item_mats.sql
-- Beli item toko dengan KOIN + BAHAN dari Inventori Tambang (batang/permata), khusus item tier bagus.
-- * item_catalog.price_mats = {"gold":8} -> kunci = goods tas Tambang (tambang_player.bag.goods): copper|iron|gold|lapis|amethyst|diamond.
-- * buy_item memotong Koin/Emerald (seperti sebelumnya) DAN bahan dalam SATU transaksi. Kurang salah satu = batal total.
-- * Urutan kunci baris: tambang_player dulu, baru dompet — sama dengan RPC tambang (hindari deadlock).
-- Daftar harga bahan = salinan assets/js/item-mats.js (dijaga tests/item-mats-parity.test.js). Aman diulang.

alter table public.item_catalog add column if not exists price_mats jsonb;

update public.item_catalog c set price_mats = v.m
from (values
  ('dice.lapis',      '{"lapis":8}'::jsonb),
  ('dice.emas',       '{"gold":8}'::jsonb),
  ('dice.amethyst',   '{"amethyst":10}'::jsonb),
  ('dice.diamond',    '{"diamond":10}'::jsonb),
  ('aura.amethyst',   '{"amethyst":6}'::jsonb)
) as v(id, m)
where c.id = v.id;

create or replace function public.buy_item(p_item_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid  uuid := auth.uid();
  v_it   public.item_catalog;
  v_res  jsonb;
  v_have int;
  v_c    bigint;
  v_g    bigint;
  v_bag  jsonb;
  v_goods jsonb;
  k      text;
  n      int;
  v_need jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_it from public.item_catalog where id = p_item_id;
  if not found or v_it.starter or (v_it.price_coins is null and v_it.price_gems is null) or v_it.kind = 'powerup' then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;
  v_c := coalesce(v_it.price_coins, 0);
  v_g := coalesce(v_it.price_gems, 0);

  -- bahan: kunci tas Tambang LEBIH DULU (urutan sama dengan RPC tambang), lalu dompet.
  if v_it.price_mats is not null then
    select bag into v_bag from public.tambang_player where user_id = v_uid for update;
    v_goods := coalesce(v_bag -> 'goods', '{}'::jsonb);
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;   -- serialisasi: tidak ada beli ganda/balapan

  select qty into v_have from public.player_inventory where user_id = v_uid and item_id = p_item_id;
  if v_have is not null and not v_it.stackable then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
  end if;

  if v_it.price_mats is not null then
    for k, n in select key, value::int from jsonb_each_text(v_it.price_mats) loop
      if coalesce((v_goods ->> k)::int, 0) < n then
        return jsonb_build_object('ok', false, 'reason', 'bahan-kurang', 'butuh', v_it.price_mats, 'punya', v_goods);
      end if;
    end loop;
  end if;

  begin
    v_res := public._wallet_apply(v_uid, -v_c, -v_g, 'buy',
               case when v_it.stackable then p_item_id || '#' || (coalesce(v_have, 0) + 1) else p_item_id end);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then
      return jsonb_build_object('ok', false, 'reason', 'saldo-kurang',
        'kurang', v_c - (select coins from public.player_wallet where user_id = v_uid));
    elsif sqlerrm = 'INSUFFICIENT_GEMS' then
      return jsonb_build_object('ok', false, 'reason', 'gem-kurang',
        'kurang', v_g - (select gems from public.player_wallet where user_id = v_uid));
    end if;
    raise;
  end;
  if (v_res ->> 'duplicate')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
  end if;

  if v_it.price_mats is not null then
    v_need := v_it.price_mats;
    for k, n in select key, value::int from jsonb_each_text(v_need) loop
      v_goods := jsonb_set(v_goods, array[k], to_jsonb(coalesce((v_goods ->> k)::int, 0) - n));
    end loop;
    update public.tambang_player set bag = jsonb_set(bag, '{goods}', v_goods), updated_at = now() where user_id = v_uid;
  end if;

  insert into public.player_inventory(user_id, item_id) values (v_uid, p_item_id)
    on conflict (user_id, item_id) do update set qty = public.player_inventory.qty + 1;
  return jsonb_build_object('ok', true, 'item', p_item_id, 'spent', v_c, 'spent_gems', v_g,
                            'spent_mats', coalesce(v_it.price_mats, '{}'::jsonb),
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.buy_item(text) from public, anon;
grant execute on function public.buy_item(text) to authenticated;
