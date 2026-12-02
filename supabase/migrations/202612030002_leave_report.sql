-- Keluar dari match online: (1) MENYERAH dicatat sebagai KALAH, (2) pemain yang OFFLINE saat match selesai (tab ditutup / koneksi putus /
-- keluar aplikasi) tetap anggota room dan bisa mengklaim hasilnya saat kembali -> laporan menang/kalah.
-- Tidak mengubah submit_match_result: klaim memakai fungsi itu apa adanya (hasil menang/kalah tetap dihitung SERVER dari snapshot room).
-- Hanya room "terverifikasi" (_room_is_verified) yang dicatat, supaya room palsu tidak bisa dipakai menambah statistik.

-- 1) MENYERAH: catat kalah (tanpa XP/koin/poin: tidak ada hadiah untuk menyerah) lalu keluarkan dari room (exit_game_room).
create or replace function public.surrender_game_room(p_room_id uuid, p_name text default null)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid  uuid := auth.uid();
  v_room public.game_rooms;
  v_name text := left(btrim(coalesce(p_name, '')), 24);
  v_rows integer;
  v_rec  boolean := false;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_game_room_member(p_room_id) then
    return jsonb_build_object('ok', false, 'reason', 'not_member');
  end if;
  select * into v_room from public.game_rooms where id = p_room_id;
  if found and v_room.status = 'playing' and public._room_is_verified(p_room_id) then
    -- 1 baris kredit per (pemain, room): menyerah/klaim/hasil normal tidak bisa saling menggandakan
    insert into public.player_room_credits(user_id, room_id, credited_at) values (v_uid, p_room_id, now())
      on conflict (user_id, room_id) do nothing;
    get diagnostics v_rows = row_count;
    if v_rows = 1 then
      if v_name = '' then v_name := 'Player'; end if;
      insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
      update public.player_stats set plays = plays + 1, streak = 0, updated_at = now() where user_id = v_uid;
      insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
      values (v_uid, left('surrender:' || p_room_id::text, 80), false, 'online',
              case when jsonb_array_length(v_room.players) between 1 and 8 then jsonb_array_length(v_room.players) end,
              0, 0, jsonb_build_object('surrendered', true))
      on conflict do nothing;
      v_rec := true;
    end if;
  end if;
  perform public.exit_game_room(p_room_id);
  return jsonb_build_object('ok', true, 'recorded', v_rec);
end;
$$;
revoke all on function public.surrender_game_room(uuid, text) from public, anon;
grant execute on function public.surrender_game_room(uuid, text) to authenticated;

-- 2) KLAIM HASIL YANG TERLEWAT: room sudah 'finished', pemain masih anggota, dan belum pernah dikreditkan.
-- Mengembalikan won (dari snapshot room, bukan klaim klien) + hasil submit_match_result. already=true bila sudah tercatat sebelumnya.
create or replace function public.claim_missed_room_result(p_room_id uuid, p_name text default null)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid    uuid := auth.uid();
  v_room   public.game_rooms;
  v_widx   int;
  v_winner text;
  v_won    boolean;
  v_res    jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_game_room_member(p_room_id) then
    return jsonb_build_object('ok', false, 'reason', 'not_member');
  end if;
  select * into v_room from public.game_rooms where id = p_room_id;
  if not found or v_room.status <> 'finished' then
    return jsonb_build_object('ok', false, 'reason', 'room_not_finished');
  end if;
  if v_room.updated_at < now() - interval '24 hours' then
    return jsonb_build_object('ok', false, 'reason', 'too_old');
  end if;
  if not public._room_is_verified(p_room_id) then
    return jsonb_build_object('ok', false, 'reason', 'room_not_verified');
  end if;
  v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                 then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
  v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
  if v_winner is null then
    return jsonb_build_object('ok', false, 'reason', 'no_result');
  end if;
  v_won := (v_winner = v_uid::text);
  if exists (select 1 from public.player_room_credits where user_id = v_uid and room_id = p_room_id) then
    return jsonb_build_object('ok', true, 'already', true, 'won', v_won);
  end if;
  v_res := public.submit_match_result(left('room:' || p_room_id::text, 80), v_won, p_name, 0, p_room_id, 'online', null, null);
  return jsonb_build_object('ok', true, 'missed', true, 'won', v_won) || coalesce(v_res, '{}'::jsonb);
end;
$$;
revoke all on function public.claim_missed_room_result(uuid, text) from public, anon;
grant execute on function public.claim_missed_room_result(uuid, text) to authenticated;
