-- Ekonomi kayu Tambang: kayu tidak lagi bisa dijadikan mesin Koin.
--  1) harga jual kayu 1 -> 0.25 Koin
--  2) buka tambang, upgrade tambang (speed/cap), buka/upgrade lift BUTUH kayu dari Inventori (bag.wood)
--     (Tambang 1 tidak butuh kayu: pintu masuk pemain baru)
--     kebutuhan kayu = ceil(biaya Koin * wood_ratio). Angka di _tb_cfg() -> ubah di sana saja.
-- Pola: fungsi lama diganti nama jadi *_core, pembungkus baru memotong kayu dalam transaksi yang sama;
-- bila kayu kurang, seluruh potongan Koin ikut dibatalkan (subtransaksi).

-- Ganti nama fungsi asli -> *_base / *_core, IDEMPOTEN (aman diputar ulang, mis. lewat 01_update_to_latest.sql):
--  - bila fungsi sekarang sudah pembungkus (isinya memanggil nama baru) -> lewati
--  - bila migrasi lama baru saja membuat ulang versi asli sementara nama baru sudah ada -> hapus yang lama, lalu rename
do $wrap$
declare r record;
begin
  for r in select * from (values
    ('_tb_cfg', '', '_tb_cfg_base'),
    ('tambang_unlock', 'int', '_tb_unlock_core'),
    ('tambang_upgrade', 'int, text', '_tb_upgrade_core'),
    ('tambang_lift_upgrade', 'text', '_tb_lift_upgrade_core')
  ) as t(fname, fargs, newname)
  loop
    if to_regprocedure(format('public.%I(%s)', r.fname, r.fargs)) is not null
       and position(r.newname in pg_get_functiondef(to_regprocedure(format('public.%I(%s)', r.fname, r.fargs)))) = 0 then
      if to_regprocedure(format('public.%I(%s)', r.newname, r.fargs)) is not null then
        execute format('drop function public.%I(%s)', r.newname, r.fargs);
      end if;
      execute format('alter function public.%I(%s) rename to %I', r.fname, r.fargs, r.newname);
    end if;
  end loop;
end $wrap$;
create or replace function public._tb_cfg() returns jsonb
language sql immutable as $$
  select jsonb_set(public._tb_cfg_base() || jsonb_build_object('wood_ratio', 0.15), '{sell,wood,wood}', '0.25'::jsonb)
$$;
revoke all on function public._tb_cfg_base() from public, anon, authenticated;

revoke all on function public._tb_unlock_core(int), public._tb_upgrade_core(int, text), public._tb_lift_upgrade_core(text) from public, anon, authenticated;

create or replace function public._tb_wood_need(p_coin numeric) returns bigint
language sql immutable as $$ select ceil(p_coin * (public._tb_cfg()->>'wood_ratio')::numeric)::bigint $$;
revoke all on function public._tb_wood_need(numeric) from public, anon, authenticated;

-- potong kayu setelah core sukses; kurang -> exception (membatalkan Koin) ditangkap pemanggil
create or replace function public._tb_wood_take(p_user uuid, p_need bigint) returns void
language plpgsql security definer set search_path = public as $$
declare have bigint;
begin
  if coalesce(p_need, 0) < 1 then return; end if;
  select public._tb_bag_get(bag, 'wood', 'wood') into have from public.tambang_player where user_id = p_user for update;
  if coalesce(have, 0) < p_need then raise exception 'KAYU_KURANG:%:%', p_need, coalesce(have, 0); end if;
  update public.tambang_player set bag = public._tb_bag_add(bag, 'wood', 'wood', -p_need), updated_at = now() where user_id = p_user;
end $$;
revoke all on function public._tb_wood_take(uuid, bigint) from public, anon, authenticated;

create or replace function public.tambang_unlock(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r jsonb; need bigint;
begin
  perform public._tb_ensure(uid);
  perform 1 from public.tambang_player where user_id = uid for update;     -- kunci pemain dulu (urutan kunci: player -> wallet)
  if p_slot between 2 and 5 then need := public._tb_wood_need(public._tb_n('unlock', p_slot)); end if;
  begin
    r := public._tb_unlock_core(p_slot);
    if coalesce((r->>'ok')::boolean, true) then perform public._tb_wood_take(uid, need); end if;
  exception when others then
    if sqlerrm like 'KAYU_KURANG:%' then
      return jsonb_build_object('ok', false, 'reason', 'kayu-kurang', 'butuh', need, 'punya', split_part(sqlerrm, ':', 3)::bigint);
    end if; raise;
  end;
  return r;
end $$;

create or replace function public.tambang_upgrade(p_slot int, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r jsonb; need bigint; lv int;
begin
  perform public._tb_ensure(uid);
  perform 1 from public.tambang_player where user_id = uid for update;
  if p_kind in ('speed','cap') then
    select case when p_kind = 'speed' then speed_lv else cap_lv end into lv from public.tambang_mine where user_id = uid and slot = p_slot;
    if lv is not null and lv < 5 then
      need := public._tb_wood_need(round(public._tb_n('upc_' || p_kind, lv + 1) * public._tb_n('upf', p_slot)));
    end if;
  end if;
  begin
    r := public._tb_upgrade_core(p_slot, p_kind);
    if coalesce((r->>'ok')::boolean, true) then perform public._tb_wood_take(uid, need); end if;
  exception when others then
    if sqlerrm like 'KAYU_KURANG:%' then
      return jsonb_build_object('ok', false, 'reason', 'kayu-kurang', 'butuh', need, 'punya', split_part(sqlerrm, ':', 3)::bigint);
    end if; raise;
  end;
  return r;
end $$;

create or replace function public.tambang_lift_upgrade(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r jsonb; need bigint; p public.tambang_player;
begin
  p := public._tb_ensure(uid);
  select * into p from public.tambang_player where user_id = uid for update;
  if p_kind = 'cap' and p.lift_cap < 5 then need := public._tb_wood_need(public._tb_n('lift_cap_cost', p.lift_cap + 1));
  elsif p_kind = 'spd' and p.lift_spd < 3 then need := public._tb_wood_need(public._tb_n('lift_spd_cost', p.lift_spd + 1)); end if;
  begin
    r := public._tb_lift_upgrade_core(p_kind);
    if coalesce((r->>'ok')::boolean, true) then perform public._tb_wood_take(uid, need); end if;
  exception when others then
    if sqlerrm like 'KAYU_KURANG:%' then
      return jsonb_build_object('ok', false, 'reason', 'kayu-kurang', 'butuh', need, 'punya', split_part(sqlerrm, ':', 3)::bigint);
    end if; raise;
  end;
  return r;
end $$;

grant execute on function public.tambang_unlock(int), public.tambang_upgrade(int, text), public.tambang_lift_upgrade(text) to authenticated;
