-- Hati (paha) tahap 3: BELI PAHA dengan Emerald + PAHA SEBAGAI HADIAH CHEST. Terapkan SETELAH 202611440001_hearts_friends.sql.
--   * hearts_buy(): harga NAIK tiap beli dalam sehari (_hb_price(n), n = beli ke-berapa hari ini: 1,3,5,7,10,15, lalu +5 tiap beli),
--     maks _hb_daily() kali / hari (tanggal Asia/Jakarta), hanya bila stok < 5 (tidak mubazir). Harga kembali 1 Emerald besok.
--   * Chest: _chest_roll menambah 'hearts' (Kayu 5% / Perak 15% / Emas 30% -> 1 paha; Diamond selalu 2). chest_collect & chest_buy
--     memberikan hati lewat _hg_grant (boleh > 5, isi ulang otomatis tetap berhenti di 5) dan mengembalikan 'hearts'.
--   * hearts_get (dan hearts_buy) memuat buy_price & buy_left.
--   Mendefinisi ulang: _chest_roll (dari 202611520001), chest_collect (dari 202611430001), chest_buy (dari 202611400001), hearts_get (dari 202611440001).

alter table public.player_hearts add column if not exists buy_day date;
alter table public.player_hearts add column if not exists buy_n int not null default 0;

create or replace function public._hb_daily() returns int language sql immutable as $$ select 10 $$;
-- Harga beli ke-(p_done + 1) hari ini: 1, 3, 5, 7, 10, 15, lalu naik 5 tiap beli (20, 25, ...).
create or replace function public._hb_price(p_done int) returns int language sql immutable as $$
  select case when p_done < 0 then 1
              when p_done < 6 then (array[1, 3, 5, 7, 10, 15])[p_done + 1]
              else 15 + 5 * (p_done - 5) end
$$;
revoke all on function public._hb_price(int), public._hb_daily() from public, anon, authenticated;

-- Tambah p_n hati ke stok (menormalkan isi ulang dulu supaya tidak hilang oleh batas 5).
create or replace function public._hg_grant(p_user uuid, p_n int) returns void
language plpgsql security definer set search_path = public as $$
declare r public.player_hearts; v_cur int;
begin
  if p_n is null or p_n <= 0 then return; end if;
  perform public._hearts_ensure(p_user);
  select * into r from public.player_hearts where user_id = p_user for update;
  v_cur := public._hearts_now(r);
  if v_cur >= public._hearts_max() then
    update public.player_hearts set hearts = v_cur + p_n, regen_at = now() where user_id = p_user;
  else
    update public.player_hearts
       set hearts = v_cur + p_n, regen_at = r.regen_at + make_interval(secs => (v_cur - r.hearts) * public._hearts_regen_secs())
     where user_id = p_user;
  end if;
end;
$$;
revoke all on function public._hg_grant(uuid, int) from public, anon, authenticated;

-- Sisa jatah beli hari ini.
create or replace function public._hb_left(r public.player_hearts) returns int
language sql stable as $$
  select greatest(0, public._hb_daily() - case when r.buy_day = public._hg_today() then r.buy_n else 0 end)
$$;
-- Harga pembelian BERIKUTNYA untuk pemain ini (berdasarkan jumlah beli hari ini).
create or replace function public._hb_next(r public.player_hearts) returns int
language sql stable as $$
  select public._hb_price(case when r.buy_day = public._hg_today() then r.buy_n else 0 end)
$$;
revoke all on function public._hb_left(public.player_hearts), public._hb_next(public.player_hearts) from public, anon, authenticated;

create or replace function public.hearts_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_hearts;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._hearts_ensure(v_uid);
  perform public._hg_touch(v_uid);
  select * into r from public.player_hearts where user_id = v_uid;
  return public._hearts_json(r) || jsonb_build_object('buy_price', public._hb_next(r), 'buy_left', public._hb_left(r));
end;
$$;
revoke all on function public.hearts_get() from public, anon;
grant execute on function public.hearts_get() to authenticated;

-- Beli 1 paha. Gagal -> {ok:false, reason: gem-kurang | batas-harian | sudah-penuh | sedang-diproses}.
create or replace function public.hearts_buy() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_day date := public._hg_today(); v_wal public.player_wallet; r public.player_hearts; v_n int; v_w jsonb; v_price int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  select * into v_wal from public.player_wallet where user_id = v_uid for update;   -- kunci dompet: beli paralel diserialkan
  perform public._hearts_ensure(v_uid);
  select * into r from public.player_hearts where user_id = v_uid for update;
  if public._hearts_now(r) >= public._hearts_max() then
    return jsonb_build_object('ok', false, 'reason', 'sudah-penuh');
  end if;
  v_n := case when r.buy_day = v_day then r.buy_n else 0 end;
  if v_n >= public._hb_daily() then
    return jsonb_build_object('ok', false, 'reason', 'batas-harian', 'buy_left', 0);
  end if;
  v_price := public._hb_price(v_n);
  if v_wal.gems < v_price then
    return jsonb_build_object('ok', false, 'reason', 'gem-kurang', 'price', v_price);
  end if;

  v_w := public._wallet_apply(v_uid, 0, -v_price, 'heart_buy', v_day::text || ':' || (v_n + 1));
  if coalesce((v_w ->> 'duplicate')::boolean, false) then return jsonb_build_object('ok', false, 'reason', 'sedang-diproses'); end if;
  perform public._hg_grant(v_uid, 1);
  update public.player_hearts set buy_day = v_day, buy_n = v_n + 1 where user_id = v_uid;
  select * into r from public.player_hearts where user_id = v_uid;
  return public._hearts_json(r) || jsonb_build_object('buy_price', public._hb_next(r), 'buy_left', public._hb_left(r),
           'bought', 1, 'paid', v_price, 'gems', v_w -> 'gems');
end;
$$;
revoke all on function public.hearts_buy() from public, anon;
grant execute on function public.hearts_buy() to authenticated;

create or replace function public._chest_roll(p_kind text)
returns jsonb language plpgsql as $$
declare v_c int; v_g int := 0; v_x int := 0; v_pc numeric; v_pw text; v_pmax int; v_h int := 0;
begin
  if p_kind = 'wood' then
    v_c := 50 + floor(random() * 51)::int;  v_pc := 0.05; v_pmax := 100;
    if random() < 0.05 then v_h := 1; end if;
  elsif p_kind = 'silver' then
    v_c := 150 + floor(random() * 101)::int; v_pc := 0.12; v_pmax := 200;
    if random() < 0.15 then v_h := 1; end if;
    if random() < 0.10 then v_g := 1; end if;
  elsif p_kind = 'gold' then
    v_c := 350 + floor(random() * 151)::int; v_g := 1; v_pc := 0.20;
    if random() < 0.30 then v_h := 1; end if;
  elsif p_kind = 'diamond' then
    v_c := 1000 + floor(random() * 401)::int; v_g := 3; v_pc := 0.35; v_h := 2;
  else
    raise exception 'BAD_CHEST_KIND';
  end if;
  if random() < v_pc then   -- undian berbobot 1/harga (perlombaan eksponensial: kunci = -ln(u) * harga, terkecil menang)
    select id into v_pw from public.item_catalog
     where kind = 'powerup' and price_coins is not null and (v_pmax is null or price_coins <= v_pmax)
     order by (-ln(1 - random())) * price_coins limit 1;
  end if;
  return jsonb_build_object('coins', v_c, 'gems', v_g, 'xp', v_x, 'power', v_pw, 'hearts', v_h);
end;
$$;
revoke all on function public._chest_roll(text) from public, anon, authenticated;

create or replace function public.chest_collect(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_c public.player_chest; v_rw jsonb; v_w jsonb; v_xp int; v_pw text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select * into v_c from public.player_chest where id = p_id and user_id = v_uid for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  if v_c.status = 'collected' then return jsonb_build_object('ok', false, 'reason', 'sudah-diambil'); end if;
  if v_c.status not in ('stored', 'opening') then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;

  v_rw := public._chest_roll(v_c.kind);
  v_xp := (v_rw ->> 'xp')::int;
  v_w := public._wallet_apply(v_uid, (v_rw ->> 'coins')::bigint, (v_rw ->> 'gems')::bigint, 'chest', 'collect:' || p_id);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-diambil'); end if;

  v_pw := v_rw ->> 'power';
  if v_pw is not null then   -- Power hadiah masuk stok akun (maks 999 per jenis)
    insert into public.player_inventory(user_id, item_id, qty) values (v_uid, v_pw, 1)
      on conflict (user_id, item_id) do update set qty = least(999, public.player_inventory.qty + 1);
  end if;

  if coalesce((v_rw ->> 'hearts')::int, 0) > 0 then   -- Hati (paha) hadiah: masuk stok, boleh > 5
    perform public._hg_grant(v_uid, (v_rw ->> 'hearts')::int);
  end if;
  update public.player_chest set status = 'collected', collected_at = now() where id = p_id;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats
     set chests = chests + 1, xp = xp + v_xp, level = public.level_from_xp(xp + v_xp), updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'id', p_id, 'kind', v_c.kind,
           'coins', (v_rw ->> 'coins')::int, 'gems', (v_rw ->> 'gems')::int, 'xp', v_xp, 'power', v_pw, 'hearts', coalesce((v_rw ->> 'hearts')::int, 0),
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_collect(bigint) from public, anon;
grant execute on function public.chest_collect(bigint) to authenticated;

create or replace function public.chest_buy(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_p record; v_wal public.player_wallet; v_id bigint; v_rw jsonb; v_xp int; v_w jsonb; v_pw text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_p from public._chest_shop() where kind = p_kind;
  if not found then raise exception 'BAD_CHEST_KIND'; end if;
  perform public._wallet_ensure(v_uid);
  select * into v_wal from public.player_wallet where user_id = v_uid for update;

  if v_wal.coins < v_p.coins then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if;
  if v_wal.gems  < v_p.gems  then return jsonb_build_object('ok', false, 'reason', 'gem-kurang'); end if;

  insert into public.player_chest(user_id, kind, source, status, collected_at)
    values (v_uid, p_kind, 'shop', 'collected', now()) returning id into v_id;

  v_rw := public._chest_roll(p_kind);
  v_xp := (v_rw ->> 'xp')::int;
  perform public._wallet_apply(v_uid, -v_p.coins, -v_p.gems, 'chest_buy', 'buy:' || v_id);
  v_w := public._wallet_apply(v_uid, (v_rw ->> 'coins')::bigint, (v_rw ->> 'gems')::bigint, 'chest', 'collect:' || v_id);

  v_pw := v_rw ->> 'power';
  if v_pw is not null then   -- Power hadiah masuk stok akun (maks 999 per jenis)
    insert into public.player_inventory(user_id, item_id, qty) values (v_uid, v_pw, 1)
      on conflict (user_id, item_id) do update set qty = least(999, public.player_inventory.qty + 1);
  end if;
  if coalesce((v_rw ->> 'hearts')::int, 0) > 0 then   -- Hati (paha) hadiah: masuk stok, boleh > 5
    perform public._hg_grant(v_uid, (v_rw ->> 'hearts')::int);
  end if;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats
     set chests = chests + 1, xp = xp + v_xp, level = public.level_from_xp(xp + v_xp), updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'kind', p_kind, 'id', v_id, 'price_coins', v_p.coins, 'price_gems', v_p.gems,
           'coins', (v_rw ->> 'coins')::int, 'gems', (v_rw ->> 'gems')::int, 'xp', v_xp, 'power', v_pw, 'hearts', coalesce((v_rw ->> 'hearts')::int, 0),
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.chest_buy(text) from public, anon;
grant execute on function public.chest_buy(text) to authenticated;
