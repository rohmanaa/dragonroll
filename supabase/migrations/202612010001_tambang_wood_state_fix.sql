-- Perbaikan 202611540001: JSON keadaan yang dikembalikan dibuat SETELAH kayu dipotong (sebelumnya memuat bag lama,
-- sehingga angka kayu di klien tertinggal satu aksi). Aman dijalankan ulang.

create or replace function public.tambang_unlock(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); r jsonb; need bigint;
begin
  perform public._tb_ensure(uid);
  perform 1 from public.tambang_player where user_id = uid for update;     -- kunci pemain dulu (urutan kunci: player -> wallet)
  if p_slot between 2 and 5 then need := public._tb_wood_need(public._tb_n('unlock', p_slot)); end if;
  begin
    r := public._tb_unlock_core(p_slot);
    if coalesce((r->>'ok')::boolean, true) then perform public._tb_wood_take(uid, need); r := public._tb_state(uid); end if;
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
    if coalesce((r->>'ok')::boolean, true) then perform public._tb_wood_take(uid, need); r := public._tb_state(uid); end if;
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
    if coalesce((r->>'ok')::boolean, true) then perform public._tb_wood_take(uid, need); r := public._tb_state(uid); end if;
  exception when others then
    if sqlerrm like 'KAYU_KURANG:%' then
      return jsonb_build_object('ok', false, 'reason', 'kayu-kurang', 'butuh', need, 'punya', split_part(sqlerrm, ':', 3)::bigint);
    end if; raise;
  end;
  return r;
end $$;

grant execute on function public.tambang_unlock(int), public.tambang_upgrade(int, text), public.tambang_lift_upgrade(text) to authenticated;
