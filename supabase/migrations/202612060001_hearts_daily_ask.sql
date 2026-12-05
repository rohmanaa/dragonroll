-- Hati (paha) tahap 4: PAHA GRATIS HARIAN, BONUS MISI HARIAN, dan MINTA PAHA KE TEMAN. Terapkan SETELAH 202612050001_hearts_shop_chest.sql.
--   * hearts_daily_claim(): 1 paha gratis / hari (tanggal Asia/Jakarta), boleh > 5. Status 'daily_ready' ikut di hearts_get.
--   * quest_claim_bonus (misi harian semua selesai): +300 koin +3 Emerald (tetap) +1 paha (_hd_bonus_hearts). Didefinisi ulang dari 202611270002.
--   * hearts_request(friend): minta paha ke teman (1 / teman / hari; batas harian sama dengan kirim). hearts_friends memuat
--     asked_today (aku sudah minta) dan requested_me (dia minta aku). Meminta TIDAK memberi apa pun; hanya penanda di daftar teman.
--   Mendefinisi ulang: hearts_get (dari 202612050001), hearts_friends (dari 202611440001), quest_claim_bonus.

alter table public.player_hearts add column if not exists daily_day date;

create or replace function public._hd_bonus_hearts() returns int language sql immutable as $$ select 1 $$;
create or replace function public._hd_daily_hearts() returns int language sql immutable as $$ select 1 $$;
revoke all on function public._hd_bonus_hearts(), public._hd_daily_hearts() from public, anon, authenticated;

create table if not exists public.hearts_requests (
  requester_id uuid not null references auth.users(id) on delete cascade,
  friend_id    uuid not null references auth.users(id) on delete cascade,
  day          date not null,
  created_at   timestamptz not null default now(),
  primary key (requester_id, friend_id, day)
);
create index if not exists hearts_requests_friend_day on public.hearts_requests(friend_id, day);
alter table public.hearts_requests enable row level security;
revoke all on public.hearts_requests from public, anon, authenticated;

create or replace function public.hearts_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_hearts;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._hearts_ensure(v_uid);
  perform public._hg_touch(v_uid);
  select * into r from public.player_hearts where user_id = v_uid;
  return public._hearts_json(r) || jsonb_build_object('buy_price', public._hb_next(r), 'buy_left', public._hb_left(r),
                                                'daily_ready', coalesce(r.daily_day, date '2000-01-01') < public._hg_today());
end;
$$;
revoke all on function public.hearts_get() from public, anon;
grant execute on function public.hearts_get() to authenticated;

-- Klaim 1 paha gratis hari ini. Gagal -> {ok:false, reason:'sudah-klaim'}.
create or replace function public.hearts_daily_claim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_day date := public._hg_today(); r public.player_hearts;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._hearts_ensure(v_uid);
  select * into r from public.player_hearts where user_id = v_uid for update;
  if r.daily_day = v_day then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  perform public._hg_grant(v_uid, public._hd_daily_hearts());
  update public.player_hearts set daily_day = v_day where user_id = v_uid;
  select * into r from public.player_hearts where user_id = v_uid;
  return public._hearts_json(r) || jsonb_build_object('buy_price', public._hb_next(r), 'buy_left', public._hb_left(r),
           'daily_ready', false, 'claimed', public._hd_daily_hearts());
end;
$$;
revoke all on function public.hearts_daily_claim() from public, anon;
grant execute on function public.hearts_daily_claim() to authenticated;

-- Minta paha ke teman. Gagal -> {ok:false, reason: bukan-teman | sudah-minta | diri-sendiri}.
create or replace function public.hearts_request(p_friend uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_day date := public._hg_today(); v_n int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_friend is null or p_friend = v_uid then return jsonb_build_object('ok', false, 'reason', 'diri-sendiri'); end if;
  if not exists (select 1 from public.friendships where user_id = v_uid and friend_id = p_friend) then
    return jsonb_build_object('ok', false, 'reason', 'bukan-teman');
  end if;
  perform pg_advisory_xact_lock(hashtextextended('hearts_request:' || v_uid::text, 0));
  if exists (select 1 from public.hearts_requests where requester_id = v_uid and friend_id = p_friend and day = v_day) then
    return jsonb_build_object('ok', false, 'reason', 'sudah-minta');
  end if;
  select count(*) into v_n from public.hearts_requests where requester_id = v_uid and day = v_day;
  if v_n >= public._hg_day_limit() then
    return jsonb_build_object('ok', false, 'reason', 'batas-harian', 'limit', public._hg_day_limit());
  end if;
  insert into public.hearts_requests(requester_id, friend_id, day) values (v_uid, p_friend, v_day);
  return jsonb_build_object('ok', true, 'asked_today', v_n + 1, 'limit', public._hg_day_limit());
end;
$$;
revoke all on function public.hearts_request(uuid) from public, anon;
grant execute on function public.hearts_request(uuid) to authenticated;

create or replace function public.hearts_friends() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_day date := public._hg_today(); v_rows jsonb; v_n int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._hearts_ensure(v_uid);
  perform public._hg_touch(v_uid);
  select count(*) into v_n from public.hearts_gifts where sender_id = v_uid and day = v_day;
  select coalesce(jsonb_agg(jsonb_build_object(
           'friend_id', f.friend_id,
           'sent_today', g.sender_id is not null,
           'asked_today', q.requester_id is not null,       -- aku sudah minta paha ke dia hari ini
           'requested_me', rq.requester_id is not null,     -- dia minta paha ke aku hari ini
           'gold', public._hg_is_dormant(f.friend_id))), '[]'::jsonb)
    into v_rows
    from public.friendships f
    left join public.hearts_gifts g on g.sender_id = v_uid and g.receiver_id = f.friend_id and g.day = v_day
    left join public.hearts_requests q  on q.requester_id = v_uid and q.friend_id = f.friend_id and q.day = v_day
    left join public.hearts_requests rq on rq.requester_id = f.friend_id and rq.friend_id = v_uid and rq.day = v_day
   where f.user_id = v_uid;
  return jsonb_build_object('ok', true, 'limit', public._hg_day_limit(), 'sent_today', v_n,
                            'fee', public._hg_fee(), 'fee_gold', public._hg_fee_gold(), 'friends', v_rows);
end;
$$;
revoke all on function public.hearts_friends() from public, anon;
grant execute on function public.hearts_friends() to authenticated;

create or replace function public.quest_claim_bonus() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_q public.player_quest; v_w jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);

  if v_q.bonus then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  if exists (select 1 from public._quest_defs() d where not (d.id = any(v_q.claimed))) then
    return jsonb_build_object('ok', false, 'reason', 'terkunci');
  end if;

  v_w := public._wallet_apply(v_uid, 300, 3, 'quest_bonus', v_q.day::text);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  update public.player_quest set bonus = true, updated_at = now() where user_id = v_uid;
  perform public._hg_grant(v_uid, public._hd_bonus_hearts());   -- bonus misi harian: +1 paha
  return jsonb_build_object('ok', true, 'coins', 300, 'gems', 3, 'hearts', public._hd_bonus_hearts(),
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.quest_claim_bonus() from public, anon;
grant execute on function public.quest_claim_bonus() to authenticated;
