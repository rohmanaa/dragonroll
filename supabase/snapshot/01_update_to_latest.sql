-- ============================================================================
-- DRAGON ROLL / Ular Tangga Blok — UPDATE KE VERSI TERBARU (satu file, aman dijalankan ulang)
-- Dibuat otomatis oleh tools/build-update-sql.sh dari supabase/migrations/*.sql — JANGAN diedit manual.
-- Untuk proyek Supabase yang SUDAH berjalan: tempel seluruh isi file ini di SQL Editor lalu Run (sekali). Boleh diulang kapan saja.
-- Tidak mengubah data pemain: hanya tabel/fungsi/katalog/definisi yang disamakan ke versi terbaru.
-- Isi: 71 migrasi, urut: 202611050001 s/d 202612060001
-- ============================================================================

-- PRA: seed harga di tiga migrasi lama (frame/dice/aura) menulis price_coins untuk item yang belakangan dipindah ke harga gem.
-- Saat diputar ulang di database yang sudah punya harga gem, aturan 'satu mata uang' menolaknya. Aturan dilepas dulu dan dipasang
-- kembali oleh migrasi 202611280001_economy_phase3_gems (yang sekaligus menulis ulang harga akhirnya).
do $pra$ begin
  if to_regclass('public.item_catalog') is not null then
    alter table public.item_catalog drop constraint if exists item_catalog_one_currency;
  end if;
end $pra$;

-- ---------------------------------------------------------------------------
-- >>> 202611050001_multiplayer.sql
-- ---------------------------------------------------------------------------
-- Ular Tangga Blok: anonymous multiplayer foundation
-- Apply this file in the Supabase SQL Editor or with Supabase CLI migrations.
-- Browser clients use Supabase Anonymous Auth (auth.uid()); never expose service_role.

create table if not exists public.game_rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9]{6,8}$'),
  host_id uuid not null references auth.users(id) on delete cascade,
  is_public boolean not null default false,
  format text not null default 'solo' check (format in ('solo', 'team')),
  status text not null default 'waiting' check (status in ('waiting', 'playing', 'finished')),
  max_players smallint not null default 4 check (max_players between 2 and 4),
  players jsonb not null default '[]'::jsonb check (jsonb_typeof(players) = 'array'),
  config jsonb not null default '{}'::jsonb check (jsonb_typeof(config) = 'object'),
  game_state jsonb,
  revision bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists game_rooms_public_waiting_idx
  on public.game_rooms (format, created_at)
  where is_public = true and status = 'waiting';

create index if not exists game_rooms_host_idx on public.game_rooms (host_id);

alter table public.game_rooms enable row level security;

drop policy if exists "room members can read their room" on public.game_rooms;
create policy "room members can read their room"
  on public.game_rooms for select to authenticated
  using (players @> jsonb_build_array(jsonb_build_object('id', (select auth.uid())::text)));

revoke all on public.game_rooms from anon, authenticated;
grant select on public.game_rooms to authenticated;

create or replace function public.create_game_room(
  p_code text,
  p_name text,
  p_is_public boolean default false,
  p_format text default 'solo',
  p_max_players integer default 4,
  p_config jsonb default '{}'::jsonb
) returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_name text := left(trim(coalesce(p_name, '')), 24);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_name = '' then raise exception 'PLAYER_NAME_REQUIRED'; end if;
  delete from public.game_rooms where status = 'waiting' and updated_at < now() - interval '24 hours';
  if p_code !~ '^[A-Z0-9]{6,8}$' then raise exception 'INVALID_ROOM_CODE'; end if;
  if p_format not in ('solo', 'team') then raise exception 'INVALID_FORMAT'; end if;
  if p_max_players < 2 or p_max_players > 4 then raise exception 'INVALID_CAPACITY'; end if;
  if p_format = 'team' and p_max_players <> 4 then raise exception 'TEAM_ROOM_REQUIRES_FOUR_PLAYERS'; end if;

  insert into public.game_rooms(code, host_id, is_public, format, max_players, config, players)
  values (
    p_code, v_uid, coalesce(p_is_public, false), p_format, p_max_players,
    coalesce(p_config, '{}'::jsonb),
    jsonb_build_array(jsonb_build_object(
      'id', v_uid::text, 'name', v_name, 'ready', true,
      'team', case when p_format = 'team' then 1 else 0 end,
      'joined_at', now()
    ))
  ) returning * into v_room;
  return v_room;
end;
$$;

create or replace function public.join_game_room(
  p_code text,
  p_name text
) returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_name text := left(trim(coalesce(p_name, '')), 24);
  v_team integer := 0;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_name = '' then raise exception 'PLAYER_NAME_REQUIRED'; end if;

  select * into v_room from public.game_rooms
    where code = upper(trim(p_code)) for update;
  if not found then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.status = 'waiting' and v_room.updated_at < now() - interval '10 minutes' then raise exception 'ROOM_EXPIRED'; end if;

  if exists (select 1 from jsonb_array_elements(v_room.players) p where p->>'id' = v_uid::text) then
    return v_room;
  end if;
  if v_room.status <> 'waiting' then raise exception 'ROOM_NOT_JOINABLE'; end if;
  if jsonb_array_length(v_room.players) >= v_room.max_players then raise exception 'ROOM_FULL'; end if;

  if v_room.format = 'team' then
    select t into v_team
    from (values (1), (2)) teams(t)
    order by (select count(*) from jsonb_array_elements(v_room.players) p where (p->>'team')::integer = t), t
    limit 1;
    if (select count(*) from jsonb_array_elements(v_room.players) p where (p->>'team')::integer = v_team) >= 2 then
      raise exception 'ROOM_FULL';
    end if;
  end if;

  update public.game_rooms
  set players = players || jsonb_build_array(jsonb_build_object(
        'id', v_uid::text, 'name', v_name, 'ready', false, 'team', v_team, 'joined_at', now()
      )),
      updated_at = now()
  where id = v_room.id
  returning * into v_room;
  return v_room;
end;
$$;

create or replace function public.quick_join_game_room(
  p_name text,
  p_format text default 'solo'
) returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_name text := left(trim(coalesce(p_name, '')), 24);
  v_team integer := 0;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_name = '' then raise exception 'PLAYER_NAME_REQUIRED'; end if;
  if p_format not in ('solo', 'team') then raise exception 'INVALID_FORMAT'; end if;

  select * into v_room
  from public.game_rooms r
  where r.is_public = true and r.status = 'waiting' and r.format = p_format
    and r.updated_at > now() - interval '2 minutes'
    and jsonb_array_length(r.players) < r.max_players
    and not (r.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text)))
  order by r.created_at asc
  limit 1
  for update skip locked;

  if not found then raise exception 'NO_PUBLIC_ROOM_AVAILABLE'; end if;

  if v_room.format = 'team' then
    select t into v_team
    from (values (1), (2)) teams(t)
    order by (select count(*) from jsonb_array_elements(v_room.players) p where (p->>'team')::integer = t), t
    limit 1;
    if (select count(*) from jsonb_array_elements(v_room.players) p where (p->>'team')::integer = v_team) >= 2 then
      raise exception 'ROOM_FULL';
    end if;
  end if;

  update public.game_rooms
  set players = players || jsonb_build_array(jsonb_build_object(
        'id', v_uid::text, 'name', v_name, 'ready', false, 'team', v_team, 'joined_at', now()
      )),
      updated_at = now()
  where id = v_room.id
  returning * into v_room;
  return v_room;
end;
$$;

create or replace function public.set_game_player_ready(
  p_room_id uuid,
  p_ready boolean
) returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found or not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;
  if v_room.status <> 'waiting' then raise exception 'ROOM_NOT_WAITING'; end if;

  update public.game_rooms r
  set players = (
        select jsonb_agg(case when p->>'id' = v_uid::text
          then jsonb_set(p, '{ready}', to_jsonb(coalesce(p_ready, false)), true)
          else p end order by ord)
        from jsonb_array_elements(r.players) with ordinality as e(p, ord)
      ),
      updated_at = now()
  where r.id = p_room_id
  returning * into v_room;
  return v_room;
end;
$$;

create or replace function public.leave_game_room(p_room_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_players jsonb;
  v_new_host uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found then return false; end if;
  if v_room.status = 'playing' then raise exception 'GAME_IN_PROGRESS'; end if;
  if not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;

  select coalesce(jsonb_agg(p order by ord), '[]'::jsonb) into v_players
  from jsonb_array_elements(v_room.players) with ordinality as e(p, ord)
  where p->>'id' <> v_uid::text;

  if jsonb_array_length(v_players) = 0 then
    delete from public.game_rooms where id = p_room_id;
    return true;
  end if;

  if v_room.host_id = v_uid then
    v_new_host := (v_players->0->>'id')::uuid;
    v_players := (
      select jsonb_agg(case when p->>'id' = v_new_host::text
        then jsonb_set(p, '{kind}', '"host"'::jsonb, true)
        else p end order by ord)
      from jsonb_array_elements(v_players) with ordinality as e(p, ord)
    );
  else
    v_new_host := v_room.host_id;
  end if;

  update public.game_rooms
  set players = v_players, host_id = v_new_host, updated_at = now()
  where id = p_room_id;
  return true;
end;
$$;

create or replace function public.start_game_room(
  p_room_id uuid,
  p_game_state jsonb default '{}'::jsonb
) returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_count integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.host_id <> v_uid then raise exception 'HOST_ONLY'; end if;
  if v_room.status <> 'waiting' then raise exception 'ROOM_NOT_WAITING'; end if;
  v_count := jsonb_array_length(v_room.players);
  if v_count < 2 then raise exception 'MINIMUM_TWO_PLAYERS'; end if;
  if v_room.format = 'team' and (v_count <> 4
    or (select count(*) from jsonb_array_elements(v_room.players) p where (p->>'team')::integer = 1) <> 2
    or (select count(*) from jsonb_array_elements(v_room.players) p where (p->>'team')::integer = 2) <> 2) then
    raise exception 'TEAM_ROOM_REQUIRES_TWO_V_TWO';
  end if;
  if exists (select 1 from jsonb_array_elements(v_room.players) p where coalesce((p->>'ready')::boolean, false) = false) then
    raise exception 'PLAYERS_NOT_READY';
  end if;

  update public.game_rooms
  set status = 'playing', game_state = coalesce(p_game_state, '{}'::jsonb),
      revision = revision + 1, updated_at = now()
  where id = p_room_id
  returning * into v_room;
  return v_room;
end;
$$;

create or replace function public.update_game_state(
  p_room_id uuid,
  p_game_state jsonb,
  p_expected_revision bigint
) returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.game_rooms
  set game_state = p_game_state,
      status = case when p_game_state->'snapshot'->>'gameOver' = 'true' then 'finished' else status end,
      revision = revision + 1, updated_at = now()
  where id = p_room_id and host_id = v_uid and status = 'playing'
    and revision = p_expected_revision
  returning * into v_room;
  if not found then
    if exists (select 1 from public.game_rooms where id = p_room_id and host_id = v_uid and status = 'playing') then
      raise exception 'REVISION_CONFLICT';
    end if;
    raise exception 'HOST_ONLY_OR_ROOM_NOT_PLAYING';
  end if;
  return v_room;
end;
$$;

grant execute on function public.create_game_room(text,text,boolean,text,integer,jsonb) to authenticated;
grant execute on function public.join_game_room(text,text) to authenticated;
grant execute on function public.quick_join_game_room(text,text) to authenticated;
grant execute on function public.set_game_player_ready(uuid,boolean) to authenticated;
grant execute on function public.leave_game_room(uuid) to authenticated;
grant execute on function public.start_game_room(uuid,jsonb) to authenticated;
grant execute on function public.update_game_state(uuid,jsonb,bigint) to authenticated;

-- Enable Postgres Changes for realtime subscriptions.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public' and tablename = 'game_rooms'
  ) then
    alter publication supabase_realtime add table public.game_rooms;
  end if;
exception when undefined_object then
  raise notice 'supabase_realtime publication not found; enable Realtime for public.game_rooms in Supabase dashboard';
end $$;

create or replace function public.set_game_room_visibility(
  p_room_id uuid,
  p_is_public boolean
) returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.game_rooms
  set is_public = coalesce(p_is_public, false), updated_at = now()
  where id = p_room_id and host_id = v_uid and status = 'waiting'
  returning * into v_room;
  if not found then raise exception 'HOST_ONLY_OR_ROOM_NOT_WAITING'; end if;
  return v_room;
end;
$$;
grant execute on function public.set_game_room_visibility(uuid,boolean) to authenticated;

create or replace function public.heartbeat_game_room(p_room_id uuid)
returns boolean language plpgsql security definer set search_path = public, auth as $$
declare v_uid uuid := auth.uid();
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 update public.game_rooms set updated_at = now() where id = p_room_id and host_id = v_uid and status in ('waiting','playing');
 return found;
end; $$;
revoke all on function public.create_game_room(text,text,boolean,text,integer,jsonb) from public, anon;
revoke all on function public.join_game_room(text,text) from public, anon;
revoke all on function public.quick_join_game_room(text,text) from public, anon;
revoke all on function public.set_game_player_ready(uuid,boolean) from public, anon;
revoke all on function public.leave_game_room(uuid) from public, anon;
revoke all on function public.start_game_room(uuid,jsonb) from public, anon;
revoke all on function public.update_game_state(uuid,jsonb,bigint) from public, anon;
revoke all on function public.set_game_room_visibility(uuid,boolean) from public, anon;
revoke all on function public.heartbeat_game_room(uuid) from public, anon;
grant execute on function public.heartbeat_game_room(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611060001_game_events.sql
-- ---------------------------------------------------------------------------
-- Langkah 2: fondasi event log multiplayer.
-- Semua aksi/kejadian ditulis sebagai event berurutan per room; semua klien memutar log yang sama.
-- "Host" = pemain biasa: setiap anggota room boleh submit event. Validasi aturan game/dadu oleh server = Tahap 2 arsitektur (bukan di sini).
-- Tidak mengubah RPC/tabel multiplayer yang sudah ada, kecuali menambah kolom game_rooms.event_seq.

alter table public.game_rooms add column if not exists event_seq bigint not null default 0;

-- Helper keanggotaan (security definer agar policy tidak rekursif).
create or replace function public.is_game_room_member(p_room_id uuid)
returns boolean language sql stable security definer set search_path = public, auth as $$
  select exists (
    select 1 from public.game_rooms r
    where r.id = p_room_id
      and r.players @> jsonb_build_array(jsonb_build_object('id', (select auth.uid())::text))
  );
$$;
revoke all on function public.is_game_room_member(uuid) from public, anon;
grant execute on function public.is_game_room_member(uuid) to authenticated;

create table if not exists public.game_events (
  id bigint generated always as identity primary key,
  room_id uuid not null references public.game_rooms(id) on delete cascade,
  seq bigint not null check (seq > 0),
  player_id uuid not null,
  type text not null check (char_length(type) between 1 and 32),
  payload jsonb not null default '{}'::jsonb check (jsonb_typeof(payload) = 'object'),
  client_event_id uuid,
  created_at timestamptz not null default now(),
  unique (room_id, seq)
);
create unique index if not exists game_events_client_event_uidx
  on public.game_events (room_id, player_id, client_event_id) where client_event_id is not null;

alter table public.game_events enable row level security;
drop policy if exists "room members can read room events" on public.game_events;
create policy "room members can read room events"
  on public.game_events for select to authenticated
  using (public.is_game_room_member(room_id));
revoke all on public.game_events from anon, authenticated;
grant select on public.game_events to authenticated;

-- Daftar type yang dikenal (kontrak event; payload detail ditentukan Langkah 3).
create or replace function public.game_event_type_allowed(p_type text)
returns boolean language sql immutable as $$
  select p_type = any (array[
    'turn_begin','roll','move','climb','bite','power_use','sfx','toast','fx',
    'totem_ask','totem_answer','totem_timeout','game_over','reward_claim','profile'
  ]);
$$;

-- Satu-satunya jalur tulis. Atomik per room (row lock) -> seq berurutan tanpa celah/race.
-- Idempoten: client_event_id yang sama dari pemain yang sama mengembalikan event lama.
create or replace function public.submit_game_action(
  p_room_id uuid,
  p_type text,
  p_payload jsonb default '{}'::jsonb,
  p_client_event_id uuid default null
) returns public.game_events
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_event public.game_events;
  v_payload jsonb := coalesce(p_payload, '{}'::jsonb);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.game_event_type_allowed(p_type) then raise exception 'INVALID_EVENT_TYPE'; end if;
  if jsonb_typeof(v_payload) <> 'object' then raise exception 'INVALID_PAYLOAD'; end if;
  if pg_column_size(v_payload) > 4096 then raise exception 'PAYLOAD_TOO_LARGE'; end if;
  -- Data privat tidak boleh masuk log yang dilihat semua pemain.
  if v_payload ?| array['coins','coin','gems','gem','xp','inventory','email','purchases'] then
    raise exception 'PRIVATE_FIELD_NOT_ALLOWED';
  end if;

  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found or not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;

  if p_client_event_id is not null then
    select * into v_event from public.game_events
      where room_id = p_room_id and player_id = v_uid and client_event_id = p_client_event_id;
    if found then return v_event; end if;
  end if;

  if v_room.status <> 'playing' then raise exception 'ROOM_NOT_PLAYING'; end if;

  update public.game_rooms set event_seq = event_seq + 1 where id = p_room_id
    returning * into v_room;
  insert into public.game_events(room_id, seq, player_id, type, payload, client_event_id)
    values (p_room_id, v_room.event_seq, v_uid, p_type, v_payload, p_client_event_id)
    returning * into v_event;
  return v_event;
end;
$$;
revoke all on function public.submit_game_action(uuid,text,jsonb,uuid) from public, anon;
grant execute on function public.submit_game_action(uuid,text,jsonb,uuid) to authenticated;

-- Profil publik per pemain: hanya ID cosmetic yang sedang dipakai (flexing). Tanpa data privat.
create or replace function public.set_game_public_profile(p_room_id uuid, p_profile jsonb)
returns public.game_rooms
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_clean jsonb := '{}'::jsonb;
  v_key text;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_profile is null or jsonb_typeof(p_profile) <> 'object' then raise exception 'INVALID_PROFILE'; end if;
  foreach v_key in array array['characterSkinId','diceId','frameId','effectId'] loop
    if p_profile ? v_key and jsonb_typeof(p_profile->v_key) = 'string' then
      if char_length(p_profile->>v_key) > 48 then raise exception 'INVALID_PROFILE'; end if;
      v_clean := v_clean || jsonb_build_object(v_key, p_profile->>v_key);
    end if;
  end loop;

  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found or not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;
  if v_room.status = 'finished' then raise exception 'ROOM_FINISHED'; end if;

  update public.game_rooms r
  set players = (
        select jsonb_agg(case when p->>'id' = v_uid::text
          then jsonb_set(p, '{public_profile}', v_clean, true) else p end order by ord)
        from jsonb_array_elements(r.players) with ordinality as e(p, ord)
      ),
      updated_at = now()
  where r.id = p_room_id
  returning * into v_room;
  return v_room;
end;
$$;
revoke all on function public.set_game_public_profile(uuid,jsonb) from public, anon;
grant execute on function public.set_game_public_profile(uuid,jsonb) to authenticated;

-- Reward idempoten: dicatat sekali per akun per (room, game). Pemberian ke PlayerData tetap di klien akun itu.
create table if not exists public.game_reward_claims (
  room_id uuid not null references public.game_rooms(id) on delete cascade,
  player_id uuid not null,
  game_id text not null check (char_length(game_id) between 1 and 64),
  claimed_at timestamptz not null default now(),
  primary key (room_id, player_id, game_id)
);
alter table public.game_reward_claims enable row level security;
revoke all on public.game_reward_claims from anon, authenticated;

-- true = klaim baru (klien boleh memberi reward ke akunnya); false = sudah pernah diklaim.
create or replace function public.claim_game_reward(p_room_id uuid, p_game_id text)
returns boolean
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_rows integer;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id;
  if not found or not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;
  if v_room.status not in ('playing','finished') then raise exception 'ROOM_NOT_STARTED'; end if;
  insert into public.game_reward_claims(room_id, player_id, game_id)
    values (p_room_id, v_uid, p_game_id) on conflict do nothing;
  get diagnostics v_rows = row_count;
  return v_rows = 1;
end;
$$;
revoke all on function public.claim_game_reward(uuid,text) from public, anon;
grant execute on function public.claim_game_reward(uuid,text) to authenticated;

-- Realtime untuk game_events.
do $$
begin
  if not exists (select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'game_events') then
    alter publication supabase_realtime add table public.game_events;
  end if;
exception when undefined_object then
  raise notice 'supabase_realtime publication not found; enable Realtime for public.game_events in the dashboard';
end $$;


-- ---------------------------------------------------------------------------
-- >>> 202611070001_exit_game_room.sql
-- ---------------------------------------------------------------------------
-- Keluar dari game yang sedang berjalan / sudah selesai.
-- Sebelumnya gameplay hanya pindah halaman, sehingga room lama tetap 'playing' dengan semua pemain
-- masih tercatat sebagai anggota (leave_game_room menolak GAME_IN_PROGRESS) dan bisa terbuka lagi.
create or replace function public.exit_game_room(p_room_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_players jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found then return false; end if;
  if not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then return false; end if;

  select coalesce(jsonb_agg(p order by ord), '[]'::jsonb) into v_players
  from jsonb_array_elements(v_room.players) with ordinality as e(p, ord)
  where p->>'id' <> v_uid::text;

  if jsonb_array_length(v_players) = 0 then
    delete from public.game_rooms where id = p_room_id;
    return true;
  end if;

  -- host keluar saat game berjalan -> game host-authoritative berakhir; room ditandai selesai.
  update public.game_rooms
  set players = v_players,
      status = case when v_room.status = 'playing' and v_room.host_id = v_uid then 'finished' else v_room.status end,
      revision = revision + 1,
      updated_at = now()
  where id = p_room_id;
  return true;
end;
$$;

grant execute on function public.exit_game_room(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611070002_room_slots.sql
-- ---------------------------------------------------------------------------
-- Host membuka slot terkunci pada room online (Solo): 2 -> 3 -> 4 pemain.
create or replace function public.set_game_room_slots(p_room_id uuid, p_max_players integer)
returns public.game_rooms
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.host_id <> v_uid then raise exception 'HOST_ONLY'; end if;
  if v_room.status <> 'waiting' then raise exception 'ROOM_NOT_WAITING'; end if;
  if v_room.format = 'team' then raise exception 'TEAM_ROOM_FIXED_AT_FOUR'; end if;
  if p_max_players < 2 or p_max_players > 4 then raise exception 'INVALID_CAPACITY'; end if;
  if p_max_players < jsonb_array_length(v_room.players) then raise exception 'SLOT_IN_USE'; end if;
  update public.game_rooms set max_players = p_max_players, updated_at = now()
  where id = p_room_id returning * into v_room;
  return v_room;
end;
$$;
grant execute on function public.set_game_room_slots(uuid,integer) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611070003_friendships.sql
-- ---------------------------------------------------------------------------
-- Teman nyata: daftar teman disimpan per pemain (dua arah). Status online datang dari Realtime Presence.
create table if not exists public.friendships (
  user_id uuid not null references auth.users(id) on delete cascade,
  friend_id uuid not null references auth.users(id) on delete cascade,
  friend_name text not null,
  created_at timestamptz not null default now(),
  primary key (user_id, friend_id),
  check (user_id <> friend_id)
);
alter table public.friendships enable row level security;
drop policy if exists "read own friends" on public.friendships;
create policy "read own friends" on public.friendships for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.friendships from anon, authenticated;
grant select on public.friendships to authenticated;

create or replace function public.add_friend(p_friend_id uuid, p_friend_name text, p_my_name text)
returns boolean language plpgsql security definer set search_path = public, auth as $$
declare v_uid uuid := auth.uid(); v_fn text := left(trim(coalesce(p_friend_name,'')),24); v_mn text := left(trim(coalesce(p_my_name,'')),24);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_friend_id = v_uid then raise exception 'CANNOT_ADD_SELF'; end if;
  if v_fn = '' or v_mn = '' then raise exception 'NAME_REQUIRED'; end if;
  if not exists (select 1 from auth.users where id = p_friend_id) then raise exception 'USER_NOT_FOUND'; end if;
  insert into public.friendships(user_id, friend_id, friend_name) values (v_uid, p_friend_id, v_fn)
    on conflict (user_id, friend_id) do update set friend_name = excluded.friend_name;
  insert into public.friendships(user_id, friend_id, friend_name) values (p_friend_id, v_uid, v_mn)
    on conflict (user_id, friend_id) do update set friend_name = excluded.friend_name;
  return true;
end; $$;

create or replace function public.remove_friend(p_friend_id uuid)
returns boolean language plpgsql security definer set search_path = public, auth as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  delete from public.friendships where (user_id = auth.uid() and friend_id = p_friend_id) or (user_id = p_friend_id and friend_id = auth.uid());
  return true;
end; $$;

grant execute on function public.add_friend(uuid,text,text) to authenticated;
grant execute on function public.remove_friend(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611070004_friend_requests.sql
-- ---------------------------------------------------------------------------
-- Permintaan pertemanan (menggantikan add_friend yang langsung menambah tanpa persetujuan).
create table if not exists public.friend_requests (
  from_id uuid not null references auth.users(id) on delete cascade,
  to_id uuid not null references auth.users(id) on delete cascade,
  from_name text not null,
  created_at timestamptz not null default now(),
  primary key (from_id, to_id),
  check (from_id <> to_id)
);
alter table public.friend_requests enable row level security;
drop policy if exists "read own requests" on public.friend_requests;
create policy "read own requests" on public.friend_requests for select to authenticated
  using (to_id = (select auth.uid()) or from_id = (select auth.uid()));
revoke all on public.friend_requests from anon, authenticated;
grant select on public.friend_requests to authenticated;

drop function if exists public.add_friend(uuid, text, text);

create or replace function public.send_friend_request(
  p_target_id uuid, p_username text, p_my_name text, p_target_name text default null
) returns text language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_target uuid := p_target_id;
  v_tname text;
  v_mn text := left(trim(coalesce(p_my_name, '')), 24);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_mn = '' then raise exception 'NAME_REQUIRED'; end if;
  if v_target is null then
    select u.id, coalesce(u.raw_user_meta_data->>'username', p_username) into v_target, v_tname
    from auth.users u
    where lower(u.raw_user_meta_data->>'username') = lower(trim(coalesce(p_username, '')))
      and coalesce(u.is_anonymous, false) = false
    limit 1;
  else
    select coalesce(u.raw_user_meta_data->>'username', u.raw_user_meta_data->>'display_name', nullif(left(trim(coalesce(p_target_name, '')), 24), ''))
      into v_tname from auth.users u where u.id = v_target;
  end if;
  if v_target is null or v_tname is null then raise exception 'USER_NOT_FOUND'; end if;
  if v_target = v_uid then raise exception 'CANNOT_ADD_SELF'; end if;
  if exists (select 1 from public.friendships where user_id = v_uid and friend_id = v_target) then raise exception 'ALREADY_FRIENDS'; end if;

  -- sudah ada permintaan dari dia ke kita -> langsung berteman
  if exists (select 1 from public.friend_requests where from_id = v_target and to_id = v_uid) then
    insert into public.friendships(user_id, friend_id, friend_name) values (v_uid, v_target, left(v_tname, 24))
      on conflict (user_id, friend_id) do update set friend_name = excluded.friend_name;
    insert into public.friendships(user_id, friend_id, friend_name) values (v_target, v_uid, v_mn)
      on conflict (user_id, friend_id) do update set friend_name = excluded.friend_name;
    delete from public.friend_requests where from_id = v_target and to_id = v_uid;
    return 'accepted';
  end if;

  insert into public.friend_requests(from_id, to_id, from_name) values (v_uid, v_target, v_mn)
    on conflict (from_id, to_id) do update set from_name = excluded.from_name;
  return 'sent';
end; $$;

create or replace function public.accept_friend_request(p_from_id uuid, p_my_name text)
returns boolean language plpgsql security definer set search_path = public, auth as $$
declare v_uid uuid := auth.uid(); v_req public.friend_requests; v_mn text := left(trim(coalesce(p_my_name, '')), 24);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_mn = '' then raise exception 'NAME_REQUIRED'; end if;
  select * into v_req from public.friend_requests where from_id = p_from_id and to_id = v_uid;
  if not found then raise exception 'REQUEST_NOT_FOUND'; end if;
  insert into public.friendships(user_id, friend_id, friend_name) values (v_uid, p_from_id, left(v_req.from_name, 24))
    on conflict (user_id, friend_id) do update set friend_name = excluded.friend_name;
  insert into public.friendships(user_id, friend_id, friend_name) values (p_from_id, v_uid, v_mn)
    on conflict (user_id, friend_id) do update set friend_name = excluded.friend_name;
  delete from public.friend_requests where from_id = p_from_id and to_id = v_uid;
  return true;
end; $$;

create or replace function public.decline_friend_request(p_from_id uuid)
returns boolean language plpgsql security definer set search_path = public, auth as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  delete from public.friend_requests where from_id = p_from_id and to_id = auth.uid();
  return true;
end; $$;

grant execute on function public.send_friend_request(uuid,text,text,text) to authenticated;
grant execute on function public.accept_friend_request(uuid,text) to authenticated;
grant execute on function public.decline_friend_request(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611080001_player_stats.sql
-- ---------------------------------------------------------------------------
-- Statistik pemain + leaderboard nyata (global / mingguan / teman).
-- Terapkan SETELAH 202611070003_friendships.sql (leaderboard teman membaca public.friendships)
-- dan 202611060001_game_events.sql (memakai public.is_game_room_member).
--
-- Model kepercayaan (prototipe): klien melaporkan "match selesai, menang/kalah". Server menghitung
-- poin sendiri dengan konstanta tetap, idempoten per match_id, dan membatasi 1 match per 45 detik.
-- Ini BUKAN anti-cheat: klien yang dimodifikasi tetap bisa mengirim hasil palsu (pelan-pelan).
-- Jangan pakai untuk hadiah bernilai uang.

create table if not exists public.player_stats (
  user_id       uuid primary key references auth.users(id) on delete cascade,
  name          text   not null default 'Player' check (char_length(name) between 1 and 24),
  xp            bigint not null default 0 check (xp >= 0),
  level         int    not null default 1 check (level >= 1),
  plays         int    not null default 0 check (plays >= 0),
  wins          int    not null default 0 check (wins >= 0),
  streak        int    not null default 0 check (streak >= 0),
  best_streak   int    not null default 0 check (best_streak >= 0),
  points        bigint not null default 0 check (points >= 0),
  week_key      date   not null default (date_trunc('week', now() at time zone 'utc'))::date,
  week_points   bigint not null default 0 check (week_points >= 0),
  last_match_at timestamptz,
  updated_at    timestamptz not null default now()
);
create index if not exists player_stats_points_idx on public.player_stats (points desc);
create index if not exists player_stats_week_idx   on public.player_stats (week_key, week_points desc);

create table if not exists public.player_match_results (
  user_id    uuid not null references auth.users(id) on delete cascade,
  match_id   text not null check (char_length(match_id) between 1 and 80),
  created_at timestamptz not null default now(),
  primary key (user_id, match_id)
);

alter table public.player_stats enable row level security;
alter table public.player_match_results enable row level security;
revoke all on public.player_stats from anon, authenticated;
revoke all on public.player_match_results from anon, authenticated;
-- Tanpa policy & tanpa grant: tabel hanya dapat diakses lewat fungsi security definer di bawah.

-- Level dari total XP. HARUS sama dengan player-data.js: butuh 400 + 100*(L-1) XP untuk naik dari level L.
create or replace function public.level_from_xp(p_xp bigint)
returns int language plpgsql immutable as $$
declare v_level int := 1; v_left bigint := greatest(coalesce(p_xp, 0), 0);
begin
  while v_level < 999 and v_left >= 400 + 100 * (v_level - 1) loop
    v_left := v_left - (400 + 100 * (v_level - 1));
    v_level := v_level + 1;
  end loop;
  return v_level;
end;
$$;

-- Catat hasil 1 match untuk pemain yang sedang login (termasuk anonim).
-- p_room_id: isi untuk match online (wajib anggota room). Kosong untuk lawan CPU.
create or replace function public.submit_match_result(
  p_match_id text,
  p_won boolean,
  p_name text,
  p_xp_total bigint default 0,
  p_room_id uuid default null
) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  v_uid  uuid := auth.uid();
  v_name text := left(btrim(coalesce(p_name, '')), 24);
  v_wk   date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_rows integer;
  v_s    public.player_stats;
  v_pts  int := case when coalesce(p_won, false) then 100 else 10 end;
  v_xp   bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_match_id is null or char_length(p_match_id) not between 1 and 80 then raise exception 'BAD_MATCH_ID'; end if;
  if v_name = '' then v_name := 'Player'; end if;
  if p_room_id is not null and not public.is_game_room_member(p_room_id) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;

  insert into public.player_match_results(user_id, match_id) values (v_uid, p_match_id)
    on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

  insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  -- Batas kecepatan: hasil terlalu rapat diabaikan (token tetap terpakai, tidak diulang klien).
  if v_s.last_match_at is not null and v_s.last_match_at > now() - interval '45 seconds' then
    return jsonb_build_object('ok', true, 'ignored', 'too_fast');
  end if;

  if v_s.week_key <> v_wk then v_s.week_key := v_wk; v_s.week_points := 0; end if;
  v_xp := greatest(v_s.xp, least(greatest(coalesce(p_xp_total, 0), 0), 1000000)); -- kosmetik, tidak dipakai untuk peringkat

  update public.player_stats set
    name          = v_name,
    xp            = v_xp,
    level         = public.level_from_xp(v_xp),
    plays         = v_s.plays + 1,
    wins          = v_s.wins + (case when coalesce(p_won, false) then 1 else 0 end),
    streak        = case when coalesce(p_won, false) then v_s.streak + 1 else 0 end,
    best_streak   = greatest(v_s.best_streak, case when coalesce(p_won, false) then v_s.streak + 1 else 0 end),
    points        = v_s.points + v_pts,
    week_key      = v_s.week_key,
    week_points   = v_s.week_points + v_pts,
    last_match_at = now(),
    updated_at    = now()
  where user_id = v_uid;

  return jsonb_build_object('ok', true, 'duplicate', false, 'points', v_pts);
end;
$$;
revoke all on function public.submit_match_result(text, boolean, text, bigint, uuid) from public, anon;
grant execute on function public.submit_match_result(text, boolean, text, bigint, uuid) to authenticated;

-- Leaderboard. scope: 'global' (total poin), 'weekly' (poin minggu ini, reset Senin 00:00 UTC),
-- 'friends' (kamu + temanmu). Mengembalikan top-N, ditambah barismu sendiri bila di luar top-N.
create or replace function public.get_leaderboard(p_scope text, p_limit int default 50)
returns table (pos bigint, uid uuid, pname text, lvl int, score bigint, wins int, plays int, is_me boolean)
language plpgsql stable security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_wk  date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_lim int  := least(greatest(coalesce(p_limit, 50), 1), 100);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_scope is null or p_scope not in ('global', 'weekly', 'friends') then raise exception 'BAD_SCOPE'; end if;
  return query
  with base as (
    select s.user_id as b_uid, s.name as b_name, s.level as b_lvl, s.wins as b_wins, s.plays as b_plays,
           case when p_scope = 'weekly' then (case when s.week_key = v_wk then s.week_points else 0 end)
                else s.points end as b_score
    from public.player_stats s
    where s.plays > 0
      and (p_scope <> 'friends'
           or s.user_id = v_uid
           or s.user_id in (select f.friend_id from public.friendships f where f.user_id = v_uid))
  ), ranked as (
    select b.*, rank() over (order by b.b_score desc, b.b_wins desc) as b_pos
    from base b
    where p_scope <> 'weekly' or b.b_score > 0
  )
  select r.b_pos, r.b_uid, r.b_name, r.b_lvl, r.b_score, r.b_wins, r.b_plays, (r.b_uid = v_uid)
  from ranked r
  where r.b_pos <= v_lim or r.b_uid = v_uid
  order by r.b_pos, r.b_name;
end;
$$;
revoke all on function public.get_leaderboard(text, int) from public, anon;
grant execute on function public.get_leaderboard(text, int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611090001_player_progress.sql
-- ---------------------------------------------------------------------------
-- Progres pemain nyata untuk halaman Profil (menggantikan angka mockup di profile.html).
-- Terapkan SETELAH 202611080001_player_stats.sql.
--
-- Isi:
--   1. Kolom counter baru di player_stats (peti, naga, tangga, ular, skill, dadu, login, dst).
--   2. player_match_history  -> modal "Riwayat".
--   3. achievement_defs + player_achievement_claims -> achievement & klaim reward anti-dobel.
--   4. submit_match_result v2 (kompatibel: parameter baru punya default).
--   5. bump_player_counter, record_daily_login, get_my_profile, get_match_history, claim_achievement.
--
-- Model kepercayaan sama dengan migrasi sebelumnya: klien melaporkan, server membatasi (clamp per match,
-- idempoten per match_id, 1 match / 45 detik). BUKAN anti-cheat; jangan pakai untuk hadiah bernilai uang.
-- Dompet (coins/gems) masih lokal di PlayerData; server hanya mencatat klaim agar tidak bisa diklaim dua kali.

-- ============ 1. Counter baru ============
alter table public.player_stats
  add column if not exists chests            int  not null default 0 check (chests >= 0),
  add column if not exists dragon_hits       int  not null default 0 check (dragon_hits >= 0),
  add column if not exists ladders           int  not null default 0 check (ladders >= 0),
  add column if not exists snakes            int  not null default 0 check (snakes >= 0),
  add column if not exists skills_used       int  not null default 0 check (skills_used >= 0),
  add column if not exists dice_rolls        int  not null default 0 check (dice_rolls >= 0),
  add column if not exists login_days        int  not null default 0 check (login_days >= 0),
  add column if not exists login_streak      int  not null default 0 check (login_streak >= 0),
  add column if not exists best_login_streak int  not null default 0 check (best_login_streak >= 0),
  add column if not exists last_login_date   date,
  add column if not exists skill_wins        text[] not null default '{}',   -- skill berbeda yang pernah dipakai saat menang
  add column if not exists missions_done     int  not null default 0 check (missions_done >= 0),
  add column if not exists events_joined     int  not null default 0 check (events_joined >= 0);

-- ============ 2. Riwayat match ============
create table if not exists public.player_match_history (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  match_id   text not null check (char_length(match_id) between 1 and 80),
  won        boolean not null,
  mode       text not null default 'cpu' check (mode in ('cpu', 'online')),
  players    int,
  xp_gain    int not null default 0,
  points     int not null default 0,
  detail     jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (user_id, match_id)
);
create index if not exists player_match_history_user_idx
  on public.player_match_history (user_id, created_at desc);
alter table public.player_match_history enable row level security;
revoke all on public.player_match_history from anon, authenticated;

-- ============ 3. Achievement ============
create table if not exists public.achievement_defs (
  id           text primary key,
  source       text not null check (source in ('server', 'client')),  -- client = nilai dari dompet/inventori lokal
  stat         text not null,
  tiers        int[] not null check (cardinality(tiers) = 3),
  reward_coins int[] not null default '{250,750,2000}' check (cardinality(reward_coins) = 3),
  reward_gems  int[] not null default '{5,10,25}'      check (cardinality(reward_gems) = 3),
  sort         int not null default 0
);
-- Sama persis dengan ACH di profile.html.
insert into public.achievement_defs (id, source, stat, tiers, sort) values
  ('peti',     'server', 'chests',            '{10,50,200}',     1),
  ('naga',     'server', 'dragon_hits',       '{3,10,30}',       2),
  ('aktif',    'server', 'plays',             '{10,50,200}',     3),
  ('menang',   'server', 'wins',              '{3,50,200}',      4),
  ('tangga',   'server', 'ladders',           '{10,50,150}',     5),
  ('ular',     'server', 'snakes',            '{10,50,150}',     6),
  ('skill',    'server', 'skills_used',       '{10,50,200}',     7),
  ('dadu',     'server', 'dice_rolls',        '{50,250,1000}',   8),
  ('papan',    'server', 'plays',             '{5,50,200}',      9),
  ('login',    'server', 'best_login_streak', '{3,7,30}',       10),
  ('streak',   'server', 'best_streak',       '{2,5,10}',       11),
  ('skin',     'client', 'skins',             '{2,10,25}',      12),
  ('emerald',  'client', 'emerald',           '{10,100,500}',   13),
  ('strategi', 'server', 'skill_wins',        '{2,5,10}',       14),
  ('legenda',  'server', 'wins',              '{500,1000,2000}', 15)
on conflict (id) do update
  set source = excluded.source, stat = excluded.stat, tiers = excluded.tiers, sort = excluded.sort;
alter table public.achievement_defs enable row level security;
revoke all on public.achievement_defs from anon, authenticated;
grant select on public.achievement_defs to authenticated;
drop policy if exists "read achievement defs" on public.achievement_defs;
create policy "read achievement defs" on public.achievement_defs for select to authenticated using (true);

create table if not exists public.player_achievement_claims (
  user_id        uuid not null references auth.users(id) on delete cascade,
  achievement_id text not null references public.achievement_defs(id) on delete cascade,
  claimed        int  not null default 0 check (claimed between 0 and 3),
  updated_at     timestamptz not null default now(),
  primary key (user_id, achievement_id)
);
alter table public.player_achievement_claims enable row level security;
revoke all on public.player_achievement_claims from anon, authenticated;

-- ============ Helper ============
create or replace function public._clamp_json_int(j jsonb, k text, hi int)
returns int language plpgsql immutable as $$
begin
  return least(greatest(coalesce((j ->> k)::int, 0), 0), hi);
exception when others then
  return 0;
end;
$$;

create or replace function public.player_stat_value(s public.player_stats, p_stat text)
returns bigint language sql immutable as $$
  select case p_stat
    when 'chests'            then s.chests
    when 'dragon_hits'       then s.dragon_hits
    when 'plays'             then s.plays
    when 'wins'              then s.wins
    when 'ladders'           then s.ladders
    when 'snakes'            then s.snakes
    when 'skills_used'       then s.skills_used
    when 'dice_rolls'        then s.dice_rolls
    when 'best_login_streak' then s.best_login_streak
    when 'best_streak'       then s.best_streak
    when 'skill_wins'        then cardinality(s.skill_wins)
    else 0
  end::bigint;
$$;

-- ============ 4. submit_match_result v2 ============
-- p_stats contoh: {"dice":24,"ladders":3,"snakes":2,"skills":4,"dragon_hits":1,"skill_ids":["pedang","totem"]}
-- Tiap angka di-clamp per match. p_mode: 'cpu' | 'online' (default: online bila p_room_id ada).
drop function if exists public.submit_match_result(text, boolean, text, bigint, uuid);
create or replace function public.submit_match_result(
  p_match_id text,
  p_won boolean,
  p_name text,
  p_xp_total bigint default 0,
  p_room_id uuid default null,
  p_mode text default null,
  p_players int default null,
  p_stats jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  v_uid   uuid := auth.uid();
  v_name  text := left(btrim(coalesce(p_name, '')), 24);
  v_wk    date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_rows  integer;
  v_s     public.player_stats;
  v_won   boolean := coalesce(p_won, false);
  v_pts   int := case when coalesce(p_won, false) then 100 else 10 end;
  v_xp    bigint;
  v_mode  text := case when p_mode in ('cpu', 'online') then p_mode
                       when p_room_id is not null then 'online' else 'cpu' end;
  v_dice  int := public._clamp_json_int(p_stats, 'dice', 300);
  v_lad   int := public._clamp_json_int(p_stats, 'ladders', 60);
  v_snk   int := public._clamp_json_int(p_stats, 'snakes', 60);
  v_skl   int := public._clamp_json_int(p_stats, 'skills', 100);
  v_drg   int := public._clamp_json_int(p_stats, 'dragon_hits', 100);
  v_ids   text[] := '{}';
  v_swins text[];
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_match_id is null or char_length(p_match_id) not between 1 and 80 then raise exception 'BAD_MATCH_ID'; end if;
  if v_name = '' then v_name := 'Player'; end if;
  if p_room_id is not null and not public.is_game_room_member(p_room_id) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;

  insert into public.player_match_results(user_id, match_id) values (v_uid, p_match_id)
    on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

  insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  if v_s.last_match_at is not null and v_s.last_match_at > now() - interval '45 seconds' then
    return jsonb_build_object('ok', true, 'ignored', 'too_fast');
  end if;

  if v_s.week_key <> v_wk then v_s.week_key := v_wk; v_s.week_points := 0; end if;
  v_xp := greatest(v_s.xp, least(greatest(coalesce(p_xp_total, 0), 0), 1000000));

  -- skill unik yang dipakai saat MENANG (untuk achievement "Ahli Strategi")
  v_swins := v_s.skill_wins;
  if v_won and p_stats is not null and jsonb_typeof(p_stats -> 'skill_ids') = 'array' then
    select coalesce(array_agg(left(x, 30)), '{}') into v_ids
    from (select jsonb_array_elements_text(p_stats -> 'skill_ids') as x limit 8) q
    where btrim(x) <> '';
    select coalesce(array_agg(x order by x), '{}') into v_swins
    from (select distinct x from unnest(v_s.skill_wins || v_ids) as x limit 40) q;
  end if;

  update public.player_stats set
    name          = v_name,
    xp            = v_xp,
    level         = public.level_from_xp(v_xp),
    plays         = v_s.plays + 1,
    wins          = v_s.wins + (case when v_won then 1 else 0 end),
    streak        = case when v_won then v_s.streak + 1 else 0 end,
    best_streak   = greatest(v_s.best_streak, case when v_won then v_s.streak + 1 else 0 end),
    points        = v_s.points + v_pts,
    week_key      = v_s.week_key,
    week_points   = v_s.week_points + v_pts,
    dice_rolls    = v_s.dice_rolls + v_dice,
    ladders       = v_s.ladders + v_lad,
    snakes        = v_s.snakes + v_snk,
    skills_used   = v_s.skills_used + v_skl,
    dragon_hits   = v_s.dragon_hits + v_drg,
    skill_wins    = v_swins,
    last_match_at = now(),
    updated_at    = now()
  where user_id = v_uid;

  insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
  values (v_uid, p_match_id, v_won, v_mode, case when p_players between 1 and 8 then p_players end,
          (v_xp - v_s.xp)::int, v_pts,
          jsonb_build_object('dice', v_dice, 'ladders', v_lad, 'snakes', v_snk, 'skills', v_skl, 'dragon_hits', v_drg))
  on conflict do nothing;

  -- simpan 50 riwayat terakhir saja
  delete from public.player_match_history h
  where h.user_id = v_uid
    and h.id not in (select id from public.player_match_history
                     where user_id = v_uid order by created_at desc, id desc limit 50);

  return jsonb_build_object('ok', true, 'duplicate', false, 'points', v_pts);
end;
$$;
revoke all on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) from public, anon;
grant execute on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) to authenticated;

-- ============ 5a. Counter di luar match (peti, misi, event) ============
create or replace function public.bump_player_counter(p_kind text, p_amount int default 1)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_amt int := coalesce(p_amount, 1);
  v_val int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_kind not in ('chests', 'missions_done', 'events_joined') then raise exception 'BAD_KIND'; end if;
  if v_amt not between 1 and 20 then raise exception 'BAD_AMOUNT'; end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;

  update public.player_stats set
    chests        = chests        + case when p_kind = 'chests'        then v_amt else 0 end,
    missions_done = missions_done + case when p_kind = 'missions_done' then v_amt else 0 end,
    events_joined = events_joined + case when p_kind = 'events_joined' then v_amt else 0 end,
    updated_at    = now()
  where user_id = v_uid;

  select case p_kind when 'chests' then chests when 'missions_done' then missions_done else events_joined end
    into v_val from public.player_stats where user_id = v_uid;
  return jsonb_build_object('ok', true, 'kind', p_kind, 'value', v_val);
end;
$$;
revoke all on function public.bump_player_counter(text, int) from public, anon;
grant execute on function public.bump_player_counter(text, int) to authenticated;

-- ============ 5b. Login harian (hari dihitung WIB) ============
create or replace function public.record_daily_login()
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid   uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Jakarta')::date;
  v_s     public.player_stats;
  v_new   int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  if v_s.last_login_date = v_today then
    return jsonb_build_object('ok', true, 'new_day', false, 'login_streak', v_s.login_streak,
                              'best_login_streak', v_s.best_login_streak, 'login_days', v_s.login_days);
  end if;

  v_new := case when v_s.last_login_date = v_today - 1 then v_s.login_streak + 1 else 1 end;
  update public.player_stats set
    login_streak      = v_new,
    best_login_streak = greatest(v_s.best_login_streak, v_new),
    login_days        = v_s.login_days + 1,
    last_login_date   = v_today,
    updated_at        = now()
  where user_id = v_uid;

  return jsonb_build_object('ok', true, 'new_day', true, 'login_streak', v_new,
                            'best_login_streak', greatest(v_s.best_login_streak, v_new),
                            'login_days', v_s.login_days + 1);
end;
$$;
revoke all on function public.record_daily_login() from public, anon;
grant execute on function public.record_daily_login() to authenticated;

-- ============ 5c. Semua data profil dalam 1 panggilan ============
create or replace function public.get_my_profile()
returns jsonb
language plpgsql stable security definer set search_path = public, auth as $$
declare
  v_uid  uuid := auth.uid();
  v_s    public.player_stats;
  v_rank bigint;
  v_claims jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_s from public.player_stats where user_id = v_uid;
  if not found then
    return jsonb_build_object('exists', false);
  end if;

  if v_s.plays > 0 then
    select count(*) + 1 into v_rank
    from public.player_stats o
    where o.plays > 0
      and (o.points > v_s.points or (o.points = v_s.points and o.wins > v_s.wins));
  end if;

  select coalesce(jsonb_object_agg(achievement_id, claimed), '{}'::jsonb) into v_claims
  from public.player_achievement_claims where user_id = v_uid;

  return jsonb_build_object(
    'exists', true,
    'name', v_s.name, 'level', v_s.level, 'xp', v_s.xp,
    'plays', v_s.plays, 'wins', v_s.wins, 'losses', v_s.plays - v_s.wins,
    'win_rate', case when v_s.plays > 0 then floor(v_s.wins * 100.0 / v_s.plays) else 0 end,
    'streak', v_s.streak, 'best_streak', v_s.best_streak,
    'points', v_s.points, 'week_points', case when v_s.week_key = (date_trunc('week', now() at time zone 'utc'))::date then v_s.week_points else 0 end,
    'rank', v_rank,
    'counters', jsonb_build_object(
      'chests', v_s.chests, 'dragon_hits', v_s.dragon_hits, 'ladders', v_s.ladders,
      'snakes', v_s.snakes, 'skills_used', v_s.skills_used, 'dice_rolls', v_s.dice_rolls,
      'login_days', v_s.login_days, 'login_streak', v_s.login_streak, 'best_login_streak', v_s.best_login_streak,
      'skill_wins', cardinality(v_s.skill_wins), 'missions_done', v_s.missions_done, 'events_joined', v_s.events_joined),
    'claims', v_claims
  );
end;
$$;
revoke all on function public.get_my_profile() from public, anon;
grant execute on function public.get_my_profile() to authenticated;

-- ============ 5d. Riwayat ============
create or replace function public.get_match_history(p_limit int default 20)
returns table (match_id text, won boolean, mode text, players int, xp_gain int, points int, created_at timestamptz)
language sql stable security definer set search_path = public, auth as $$
  select h.match_id, h.won, h.mode, h.players, h.xp_gain, h.points, h.created_at
  from public.player_match_history h
  where h.user_id = auth.uid()
  order by h.created_at desc, h.id desc
  limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;
revoke all on function public.get_match_history(int) from public, anon;
grant execute on function public.get_match_history(int) to authenticated;

-- ============ 5e. Klaim achievement ============
-- Untuk source 'client' (skin, emerald) kirim nilai saat ini lewat p_client_value; server membatasi ke tier tertinggi.
-- Mengembalikan total reward; klien yang menambahkan ke dompet lokal (PD.addCurrency).
create or replace function public.claim_achievement(p_id text, p_client_value bigint default null)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid   uuid := auth.uid();
  v_def   public.achievement_defs;
  v_s     public.player_stats;
  v_val   bigint;
  v_stars int;
  v_cl    int;
  v_coins int := 0;
  v_gems  int := 0;
  i int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_def from public.achievement_defs where id = p_id;
  if not found then raise exception 'BAD_ACHIEVEMENT'; end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid;

  v_val := case when v_def.source = 'client'
                then least(greatest(coalesce(p_client_value, 0), 0), v_def.tiers[3])
                else public.player_stat_value(v_s, v_def.stat) end;
  select count(*) into v_stars from unnest(v_def.tiers) t where v_val >= t;

  insert into public.player_achievement_claims(user_id, achievement_id) values (v_uid, p_id)
    on conflict do nothing;
  select claimed into v_cl from public.player_achievement_claims
    where user_id = v_uid and achievement_id = p_id for update;

  if v_cl >= v_stars then
    return jsonb_build_object('ok', false, 'reason', 'nothing_to_claim', 'stars', v_stars, 'claimed', v_cl);
  end if;

  for i in (v_cl + 1)..v_stars loop
    v_coins := v_coins + v_def.reward_coins[i];
    v_gems  := v_gems  + v_def.reward_gems[i];
  end loop;

  update public.player_achievement_claims set claimed = v_stars, updated_at = now()
    where user_id = v_uid and achievement_id = p_id;

  return jsonb_build_object('ok', true, 'stars', v_stars, 'claimed', v_stars, 'coins', v_coins, 'gems', v_gems);
end;
$$;
revoke all on function public.claim_achievement(text, bigint) from public, anon;
grant execute on function public.claim_achievement(text, bigint) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611090002_player_display_name.sql
-- ---------------------------------------------------------------------------
-- Nama tampilan di leaderboard/profil ditentukan SERVER, bukan nama kiriman klien.
-- Terapkan SETELAH 202611090001_player_progress.sql.
--
-- Akun game dibuat dengan email internal <username-huruf-kecil>@dragonroll-game.com (lihat assets/js/auth.js).
-- Email itu unik dan tidak bisa diubah pemain (tidak ada konfirmasi email), jadi dipakai sebagai sumber nama:
--   * akun terdaftar : nama = username dari akun (huruf besar/kecil dari metadata dipakai hanya bila cocok dengan email)
--   * pemain anonim  : nama dari klien, dibersihkan (karakter kontrol dibuang, spasi dirapikan, maks 24, kosong -> 'Player')
-- Efek: nama orang lain tidak bisa ditiru lewat parameter p_name di submit_match_result.

create or replace function public.player_stats_enforce_name()
returns trigger
language plpgsql security definer set search_path = public, auth as $$
declare
  v_email text;
  v_local text;
  v_meta  text;
  v_name  text;
begin
  select u.email, nullif(btrim(coalesce(u.raw_user_meta_data ->> 'username', '')), '')
    into v_email, v_meta
  from auth.users u where u.id = new.user_id;

  if v_email is not null and lower(v_email) like '%@dragonroll-game.com' then
    v_local := split_part(v_email, '@', 1);
    v_name  := case when v_meta is not null and lower(v_meta) = lower(v_local) then v_meta else v_local end;
  else
    v_name := regexp_replace(coalesce(new.name, ''), '[[:cntrl:]]+', '', 'g');
    v_name := btrim(regexp_replace(v_name, '\s+', ' ', 'g'));
  end if;

  new.name := left(coalesce(nullif(v_name, ''), 'Player'), 24);
  return new;
end;
$$;

drop trigger if exists player_stats_enforce_name on public.player_stats;
create trigger player_stats_enforce_name
  before insert or update of name on public.player_stats
  for each row execute function public.player_stats_enforce_name();

-- Rapikan baris yang sudah ada (memicu trigger di atas).
update public.player_stats set name = name;


-- ---------------------------------------------------------------------------
-- >>> 202611100001_secure_match_result.sql
-- ---------------------------------------------------------------------------
-- Tahap 3A: amankan pencatatan hasil match (XP, menang, poin leaderboard).
--
-- Sebelumnya submit_match_result memercayai klien: p_xp_total (sampai 1.000.000) dan p_won dipakai apa adanya,
-- jadi satu panggilan saja bisa menghasilkan level maksimal dan poin leaderboard.
--
-- Aturan baru (signature fungsi TIDAK berubah, klien lama tetap jalan):
--   * XP dihitung SERVER: menang +120, kalah +40. p_xp_total diabaikan.
--   * Match ONLINE (p_room_id terisi): room harus 'finished'; menang/kalah ditentukan dari pemenang di
--     game_state room (bukan p_won). Dikreditkan sekali per pemain per room per 3 menit.
--   * Match lawan CPU (tanpa room): XP dan statistik tetap dicatat, poin leaderboard = 0.
--   * Leaderboard hanya menampilkan pemain yang punya poin (>0), jadi pemain CPU-saja tidak muncul.
-- Batasan yang masih ada: hasil lawan CPU tidak bisa diverifikasi (game jalan di browser), hanya dibatasi
-- 1 match per 45 detik. Dompet koin/gem masih lokal (PlayerData) dan di luar cakupan migrasi ini.

create table if not exists public.player_room_credits (
  user_id uuid not null references auth.users(id) on delete cascade,
  room_id uuid not null references public.game_rooms(id) on delete cascade,
  credited_at timestamptz not null default now(),
  primary key (user_id, room_id)
);
alter table public.player_room_credits enable row level security;
revoke all on public.player_room_credits from anon, authenticated;

create or replace function public.submit_match_result(
  p_match_id text,
  p_won boolean,
  p_name text,
  p_xp_total bigint default 0,
  p_room_id uuid default null,
  p_mode text default null,
  p_players int default null,
  p_stats jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  c_xp_win  constant int := 120;
  c_xp_loss constant int := 40;
  c_pts_win constant int := 100;
  c_pts_loss constant int := 10;
  v_uid    uuid := auth.uid();
  v_name   text := left(btrim(coalesce(p_name, '')), 24);
  v_wk     date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_rows   integer;
  v_s      public.player_stats;
  v_room   public.game_rooms;
  v_online boolean := false;
  v_won    boolean := coalesce(p_won, false);
  v_key    text := p_match_id;
  v_widx   int;
  v_winner text;
  v_pts    int;
  v_gain   int;
  v_xp     bigint;
  v_dice  int := public._clamp_json_int(p_stats, 'dice', 300);
  v_lad   int := public._clamp_json_int(p_stats, 'ladders', 60);
  v_snk   int := public._clamp_json_int(p_stats, 'snakes', 60);
  v_skl   int := public._clamp_json_int(p_stats, 'skills', 100);
  v_drg   int := public._clamp_json_int(p_stats, 'dragon_hits', 100);
  v_ids   text[] := '{}';
  v_swins text[];
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_match_id is null or char_length(p_match_id) not between 1 and 80 then raise exception 'BAD_MATCH_ID'; end if;
  if v_name = '' then v_name := 'Player'; end if;

  if p_room_id is not null then
    if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
    select * into v_room from public.game_rooms where id = p_room_id;
    if v_room.status <> 'finished' then
      return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); -- klien boleh mencoba lagi sebentar lagi
    end if;
    v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                   then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
    v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
    if v_winner is null then
      return jsonb_build_object('ok', false, 'reason', 'no_result');
    end if;
    v_online := true;
    v_won := (v_winner = v_uid::text);   -- klaim klien (p_won) diabaikan
  end if;

  v_gain := case when v_won then c_xp_win else c_xp_loss end;
  v_pts  := case when not v_online then 0 when v_won then c_pts_win else c_pts_loss end;

  insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  if v_s.last_match_at is not null and v_s.last_match_at > now() - interval '45 seconds' then
    return jsonb_build_object('ok', true, 'ignored', 'too_fast');
  end if;

  if v_online then
    perform 1 from public.player_room_credits
      where user_id = v_uid and room_id = p_room_id and credited_at > now() - interval '3 minutes';
    if found then return jsonb_build_object('ok', true, 'duplicate', true); end if;
    insert into public.player_room_credits(user_id, room_id, credited_at) values (v_uid, p_room_id, now())
      on conflict (user_id, room_id) do update set credited_at = excluded.credited_at;
    v_key := left('room:' || p_room_id::text || ':' || to_char(now() at time zone 'utc', 'YYYYMMDDHH24MISS'), 80);
  end if;

  insert into public.player_match_results(user_id, match_id) values (v_uid, v_key) on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

  if v_s.week_key <> v_wk then v_s.week_key := v_wk; v_s.week_points := 0; end if;
  v_xp := least(v_s.xp + v_gain, 1000000);   -- XP dari server, bukan dari klien

  v_swins := v_s.skill_wins;
  if v_won and p_stats is not null and jsonb_typeof(p_stats -> 'skill_ids') = 'array' then
    select coalesce(array_agg(left(x, 30)), '{}') into v_ids
    from (select jsonb_array_elements_text(p_stats -> 'skill_ids') as x limit 8) q
    where btrim(x) <> '';
    select coalesce(array_agg(x order by x), '{}') into v_swins
    from (select distinct x from unnest(v_s.skill_wins || v_ids) as x limit 40) q;
  end if;

  update public.player_stats set
    name          = v_name,
    xp            = v_xp,
    level         = public.level_from_xp(v_xp),
    plays         = v_s.plays + 1,
    wins          = v_s.wins + (case when v_won then 1 else 0 end),
    streak        = case when v_won then v_s.streak + 1 else 0 end,
    best_streak   = greatest(v_s.best_streak, case when v_won then v_s.streak + 1 else 0 end),
    points        = v_s.points + v_pts,
    week_key      = v_s.week_key,
    week_points   = v_s.week_points + v_pts,
    dice_rolls    = v_s.dice_rolls + v_dice,
    ladders       = v_s.ladders + v_lad,
    snakes        = v_s.snakes + v_snk,
    skills_used   = v_s.skills_used + v_skl,
    dragon_hits   = v_s.dragon_hits + v_drg,
    skill_wins    = v_swins,
    last_match_at = now(),
    updated_at    = now()
  where user_id = v_uid;

  insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
  values (v_uid, v_key, v_won, case when v_online then 'online' else 'cpu' end,
          case when p_players between 1 and 8 then p_players end,
          (v_xp - v_s.xp)::int, v_pts,
          jsonb_build_object('dice', v_dice, 'ladders', v_lad, 'snakes', v_snk, 'skills', v_skl, 'dragon_hits', v_drg))
  on conflict do nothing;

  delete from public.player_match_history h
  where h.user_id = v_uid
    and h.id not in (select id from public.player_match_history
                     where user_id = v_uid order by created_at desc, id desc limit 50);

  return jsonb_build_object('ok', true, 'duplicate', false, 'won', v_won, 'online', v_online,
                            'points', v_pts, 'xp_gain', (v_xp - v_s.xp)::int);
end;
$$;
revoke all on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) from public, anon;
grant execute on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) to authenticated;

-- Leaderboard: hanya pemain yang punya poin (pemain yang hanya melawan CPU tidak tampil).
create or replace function public.get_leaderboard(p_scope text, p_limit int default 50)
returns table (pos bigint, uid uuid, pname text, lvl int, score bigint, wins int, plays int, is_me boolean)
language plpgsql stable security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  v_uid uuid := auth.uid();
  v_wk  date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_lim int  := least(greatest(coalesce(p_limit, 50), 1), 100);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_scope is null or p_scope not in ('global', 'weekly', 'friends') then raise exception 'BAD_SCOPE'; end if;
  return query
  with base as (
    select s.user_id as b_uid, s.name as b_name, s.level as b_lvl, s.wins as b_wins, s.plays as b_plays,
           case when p_scope = 'weekly' then (case when s.week_key = v_wk then s.week_points else 0 end)
                else s.points end as b_score
    from public.player_stats s
    where s.points > 0
      and (p_scope <> 'friends'
           or s.user_id = v_uid
           or s.user_id in (select f.friend_id from public.friendships f where f.user_id = v_uid))
  ), ranked as (
    select b.*, rank() over (order by b.b_score desc, b.b_wins desc) as b_pos
    from base b
    where p_scope <> 'weekly' or b.b_score > 0
  )
  select r.b_pos, r.b_uid, r.b_name, r.b_lvl, r.b_score, r.b_wins, r.b_plays, (r.b_uid = v_uid)
  from ranked r
  where r.b_pos <= v_lim or r.b_uid = v_uid
  order by r.b_pos, r.b_name;
end;
$$;
revoke all on function public.get_leaderboard(text, int) from public, anon;
grant execute on function public.get_leaderboard(text, int) to authenticated;

-- OPSIONAL (jalankan manual, tinjau dulu): XP yang sudah terlanjur dipalsukan. Batas wajar = plays * 120.
-- select user_id, name, xp, plays from public.player_stats where xp > plays * 120 + 1000 order by xp desc;


-- ---------------------------------------------------------------------------
-- >>> 202611100002_roll_game_dice.sql
-- ---------------------------------------------------------------------------
-- Tahap 1 anti-curang dadu (3B): angka dadu diundi SERVER, bukan Math.random() di browser host.
-- Hasil dicatat sebagai event 'roll' di game_events, jadi semua pemain bisa melihat log yang sama.
-- Tidak mengubah tabel/RPC lain. Terapkan setelah 202611060001_game_events.sql.
--
-- Batas yang disengaja (ditutup di tahap 3C, server menjalankan game penuh):
--  * Server belum tahu giliran siapa; ia hanya memastikan pemanggil anggota room dan target pemain anggota room.
--  * Host masih bisa memanggil fungsi ini lagi dengan p_client_event_id baru untuk "mengulang" undian.
--    Jeda minimum antar-undian per room (di bawah) hanya memperlambat itu, tidak mencegahnya.
--  * Modifier dadu (Pasti 6, Ganjil, Genap, Special Dice) masih diterapkan di klien setelah undian.

-- Waktu undian terakhir per room, untuk jeda minimum.
alter table public.game_rooms add column if not exists last_dice_at timestamptz;

-- Mengundi 1-6 untuk p_player_id (default: pemanggil), mencatatnya sebagai event 'roll', mengembalikan barisnya.
-- Idempoten: p_client_event_id yang sama dari pemanggil yang sama mengembalikan event lama (angka tidak diundi ulang).
create or replace function public.roll_game_dice(
  p_room_id uuid,
  p_player_id uuid default null,
  p_client_event_id uuid default null
) returns public.game_events
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_target uuid;
  v_room public.game_rooms;
  v_event public.game_events;
  v_value int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  v_target := coalesce(p_player_id, v_uid);

  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found or not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;
  -- Hanya host yang boleh mengundi untuk pemain lain (host menjalankan giliran tamu dan pemain AUTO).
  if v_target <> v_uid and v_room.host_id is distinct from v_uid then
    raise exception 'ROLL_FOR_OTHER_NOT_ALLOWED';
  end if;
  if not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_target::text))) then
    raise exception 'ROLL_TARGET_NOT_IN_ROOM';
  end if;

  if p_client_event_id is not null then
    select * into v_event from public.game_events
      where room_id = p_room_id and player_id = v_uid and client_event_id = p_client_event_id;
    if found then return v_event; end if;
  end if;

  if v_room.status <> 'playing' then raise exception 'ROOM_NOT_PLAYING'; end if;
  if v_room.last_dice_at is not null and v_room.last_dice_at > now() - interval '700 milliseconds' then
    raise exception 'ROLL_TOO_FAST';
  end if;

  v_value := 1 + floor(random() * 6)::int;

  update public.game_rooms
    set event_seq = event_seq + 1, last_dice_at = now()
    where id = p_room_id
    returning * into v_room;
  insert into public.game_events(room_id, seq, player_id, type, payload, client_event_id)
    values (p_room_id, v_room.event_seq, v_uid, 'roll',
            jsonb_build_object('v', v_value, 'pid', v_target::text, 'src', 'server'),
            p_client_event_id)
    returning * into v_event;
  return v_event;
end;
$$;
revoke all on function public.roll_game_dice(uuid, uuid, uuid) from public, anon;
grant execute on function public.roll_game_dice(uuid, uuid, uuid) to authenticated;

-- Event 'roll' tidak lagi boleh ditulis klien lewat jalur umum, supaya angka dadu di log hanya berasal dari server.
create or replace function public.submit_game_action(
  p_room_id uuid,
  p_type text,
  p_payload jsonb default '{}'::jsonb,
  p_client_event_id uuid default null
) returns public.game_events
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_event public.game_events;
  v_payload jsonb := coalesce(p_payload, '{}'::jsonb);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.game_event_type_allowed(p_type) then raise exception 'INVALID_EVENT_TYPE'; end if;
  if p_type = 'roll' then raise exception 'ROLL_EVENT_SERVER_ONLY'; end if;
  if jsonb_typeof(v_payload) <> 'object' then raise exception 'INVALID_PAYLOAD'; end if;
  if pg_column_size(v_payload) > 4096 then raise exception 'PAYLOAD_TOO_LARGE'; end if;
  if v_payload ?| array['coins','coin','gems','gem','xp','inventory','email','purchases'] then
    raise exception 'PRIVATE_FIELD_NOT_ALLOWED';
  end if;

  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found or not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;

  if p_client_event_id is not null then
    select * into v_event from public.game_events
      where room_id = p_room_id and player_id = v_uid and client_event_id = p_client_event_id;
    if found then return v_event; end if;
  end if;

  if v_room.status <> 'playing' then raise exception 'ROOM_NOT_PLAYING'; end if;

  update public.game_rooms set event_seq = event_seq + 1 where id = p_room_id
    returning * into v_room;
  insert into public.game_events(room_id, seq, player_id, type, payload, client_event_id)
    values (p_room_id, v_room.event_seq, v_uid, p_type, v_payload, p_client_event_id)
    returning * into v_event;
  return v_event;
end;
$$;
revoke all on function public.submit_game_action(uuid,text,jsonb,uuid) from public, anon;
grant execute on function public.submit_game_action(uuid,text,jsonb,uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611100003_dice_modes.sql
-- ---------------------------------------------------------------------------
-- Dadu dari server, tahap 3B+: modifier dadu (Pasti 6, Ganjil, Genap, Special Dice) ikut diundi/divalidasi server dan tercatat di log.
-- Terapkan setelah 202611100002_roll_game_dice.sql. Menggantikan roll_game_dice versi 3 argumen dengan versi 5 argumen.
--
-- Batas yang disengaja:
--  * Server tidak tahu apakah pemain memang punya flag Pasti 6/Ganjil/Genap atau sedang di Block 100 untuk Special Dice;
--    ia hanya mengundi di himpunan angka yang sesuai mode dan mencatat `mode` di payload event (jadi terlihat di log).
--  * Server belum tahu aturan giliran, jadi belum bisa mencegah host meminta undian lagi (butuh tahap 3C).

drop function if exists public.roll_game_dice(uuid, uuid, uuid);

create or replace function public.roll_game_dice(
  p_room_id uuid,
  p_player_id uuid default null,
  p_client_event_id uuid default null,
  p_mode text default 'normal',
  p_value int default null
) returns public.game_events
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid uuid := auth.uid();
  v_target uuid;
  v_room public.game_rooms;
  v_event public.game_events;
  v_value int;
  v_mode text := coalesce(p_mode, 'normal');
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_mode not in ('normal', 'lucky', 'odd', 'even', 'special') then raise exception 'INVALID_DICE_MODE'; end if;
  if v_mode = 'special' and (p_value is null or p_value < 1 or p_value > 6) then raise exception 'INVALID_DICE_VALUE'; end if;
  v_target := coalesce(p_player_id, v_uid);

  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found or not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;
  if v_target <> v_uid and v_room.host_id is distinct from v_uid then
    raise exception 'ROLL_FOR_OTHER_NOT_ALLOWED';
  end if;
  if not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_target::text))) then
    raise exception 'ROLL_TARGET_NOT_IN_ROOM';
  end if;

  if p_client_event_id is not null then
    select * into v_event from public.game_events
      where room_id = p_room_id and player_id = v_uid and client_event_id = p_client_event_id;
    if found then return v_event; end if;
  end if;

  if v_room.status <> 'playing' then raise exception 'ROOM_NOT_PLAYING'; end if;
  if v_room.last_dice_at is not null and v_room.last_dice_at > now() - interval '700 milliseconds' then
    raise exception 'ROLL_TOO_FAST';
  end if;

  v_value := case v_mode
    when 'lucky'   then 6
    when 'odd'     then (array[1, 3, 5])[1 + floor(random() * 3)::int]
    when 'even'    then (array[2, 4, 6])[1 + floor(random() * 3)::int]
    when 'special' then p_value
    else 1 + floor(random() * 6)::int
  end;

  update public.game_rooms
    set event_seq = event_seq + 1, last_dice_at = now()
    where id = p_room_id
    returning * into v_room;
  insert into public.game_events(room_id, seq, player_id, type, payload, client_event_id)
    values (p_room_id, v_room.event_seq, v_uid, 'roll',
            jsonb_build_object('v', v_value, 'pid', v_target::text, 'src', 'server', 'mode', v_mode),
            p_client_event_id)
    returning * into v_event;
  return v_event;
end;
$$;
revoke all on function public.roll_game_dice(uuid, uuid, uuid, text, int) from public, anon;
grant execute on function public.roll_game_dice(uuid, uuid, uuid, text, int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611100004_friend_live_names.sql
-- ---------------------------------------------------------------------------
-- Nama teman = username akun SAAT INI, bukan salinan teks lama.
-- Sebelumnya friendships.friend_name disimpan sekali saat pertemanan dibuat (nama kiriman klien, bisa 'Player-XXXX' bila saat itu
-- masih tamu) dan tidak pernah diperbarui, lalu daftar "teman online" memakainya. Fungsi ini menghitung nama dari auth.users
-- dengan aturan yang sama seperti player_stats_enforce_name (202611090002): akun game -> username dari email internal.
-- friendships.friend_name tetap ada sebagai cadangan bila akun tidak punya username (mis. pemain anonim).
-- Terapkan SETELAH 202611070003_friendships.sql.

create or replace function public.list_my_friends()
returns table (friend_id uuid, friend_name text)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  return query
  select f.friend_id,
         left(coalesce(
           case when lower(u.email) like '%@dragonroll-game.com' then
             case when nullif(btrim(coalesce(u.raw_user_meta_data ->> 'username', '')), '') is not null
                   and lower(btrim(u.raw_user_meta_data ->> 'username')) = split_part(lower(u.email), '@', 1)
                  then btrim(u.raw_user_meta_data ->> 'username')
                  else split_part(u.email, '@', 1) end
           end,
           nullif(btrim(f.friend_name), ''), 'Player'), 24)
  from public.friendships f
  left join auth.users u on u.id = f.friend_id
  where f.user_id = auth.uid()
  order by 2;
end; $$;

revoke all on function public.list_my_friends() from public, anon;
grant execute on function public.list_my_friends() to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611110001_wallet_b1.sql
-- ---------------------------------------------------------------------------
-- Dompet server, TAHAP B1 (fondasi). Terapkan SETELAH 202611100004_friend_live_names.sql.
--
-- Tujuan: saldo coins/gems pemain login disimpan SERVER, bukan localStorage, supaya tidak bisa diedit lewat devtools.
-- B1 hanya fondasi: tabel, ledger anti-dobel, fungsi internal, dan RPC BACA. Belum ada RPC yang menambah/mengurangi
-- saldo dari klien (itu B2/B3: beli di toko, reward boss, achievement, daily, misi). Klien lama tetap jalan memakai
-- PlayerData lokal sampai B2 dipasang, jadi migrasi ini aman diterapkan sendirian.
--
-- Aturan:
--   * Klien TIDAK pernah mengirim nominal. Tiap jenis reward punya RPC sendiri (B2+) dengan nominal ditentukan server.
--   * Tiap perubahan saldo = 1 baris ledger dengan kunci unik (user_id, reason, ref_key) -> klaim yang sama tidak bisa dobel.
--   * Saldo tidak boleh negatif; pembelian yang melebihi saldo ditolak dan tidak menulis apa pun.
--   * Saldo awal akun baru: 1000 coins, 0 gems (sama dengan START_COINS/START_GEMS di PlayerData). Saldo lama di
--     localStorage TIDAK diimpor (itu celah); ubah c_start_coins di _wallet_ensure bila kebijakannya berubah.

-- ============ 1. Tabel ============
create table if not exists public.player_wallet (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  coins      bigint not null default 0 check (coins between 0 and 1000000000000),
  gems       bigint not null default 0 check (gems  between 0 and 1000000000000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.player_wallet enable row level security;
revoke all on public.player_wallet from anon, authenticated;

create table if not exists public.wallet_ledger (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users(id) on delete cascade,
  delta_coins bigint not null default 0,
  delta_gems  bigint not null default 0,
  reason      text not null check (char_length(reason) between 1 and 40),
  ref_key     text not null check (char_length(ref_key) between 1 and 120),
  coins_after bigint not null,
  gems_after  bigint not null,
  created_at  timestamptz not null default now(),
  unique (user_id, reason, ref_key)
);
create index if not exists wallet_ledger_user_idx on public.wallet_ledger (user_id, id desc);
alter table public.wallet_ledger enable row level security;
revoke all on public.wallet_ledger from anon, authenticated;

-- ============ 2. Fungsi internal (TIDAK bisa dipanggil klien) ============
-- Terapkan perubahan saldo satu kali. Idempoten per (user, reason, ref_key).
-- Return {ok, duplicate, coins, gems}. Raise INSUFFICIENT_COINS / INSUFFICIENT_GEMS bila saldo kurang
-- (exception membatalkan seluruh panggilan, jadi tidak ada ledger yang tertinggal).
create or replace function public._wallet_apply(
  p_user uuid, p_dcoins bigint, p_dgems bigint, p_reason text, p_ref text
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_w    public.player_wallet;
  v_rows integer;
  v_nc   bigint;
  v_ng   bigint;
begin
  if p_user is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_reason is null or p_ref is null then raise exception 'BAD_REF'; end if;

  insert into public.player_wallet(user_id) values (p_user) on conflict (user_id) do nothing;
  select * into v_w from public.player_wallet where user_id = p_user for update;  -- kunci baris: tidak ada balapan

  v_nc := v_w.coins + coalesce(p_dcoins, 0);
  v_ng := v_w.gems  + coalesce(p_dgems, 0);

  insert into public.wallet_ledger(user_id, delta_coins, delta_gems, reason, ref_key, coins_after, gems_after)
  values (p_user, coalesce(p_dcoins, 0), coalesce(p_dgems, 0), p_reason, p_ref, v_nc, v_ng)
  on conflict (user_id, reason, ref_key) do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then
    return jsonb_build_object('ok', true, 'duplicate', true, 'coins', v_w.coins, 'gems', v_w.gems);
  end if;

  if v_nc < 0 then raise exception 'INSUFFICIENT_COINS'; end if;
  if v_ng < 0 then raise exception 'INSUFFICIENT_GEMS'; end if;

  update public.player_wallet set coins = v_nc, gems = v_ng, updated_at = now() where user_id = p_user;
  return jsonb_build_object('ok', true, 'duplicate', false, 'coins', v_nc, 'gems', v_ng);
end;
$$;
revoke all on function public._wallet_apply(uuid, bigint, bigint, text, text) from public, anon, authenticated;

-- Buat dompet akun baru dengan saldo awal (sekali; aman dipanggil berulang).
create or replace function public._wallet_ensure(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare c_start_coins constant bigint := 1000; c_start_gems constant bigint := 0;
begin
  if not exists (select 1 from public.player_wallet where user_id = p_user) then
    perform public._wallet_apply(p_user, c_start_coins, c_start_gems, 'start', 'start');
  end if;
end;
$$;
revoke all on function public._wallet_ensure(uuid) from public, anon, authenticated;

-- ============ 3. RPC baca untuk klien ============
create or replace function public.wallet_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_w public.player_wallet;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  select * into v_w from public.player_wallet where user_id = v_uid;
  return jsonb_build_object('coins', v_w.coins, 'gems', v_w.gems, 'updated_at', v_w.updated_at);
end;
$$;
revoke all on function public.wallet_get() from public, anon;
grant execute on function public.wallet_get() to authenticated;

create or replace function public.wallet_history(p_limit int default 20) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_lim int := least(greatest(coalesce(p_limit, 20), 1), 100);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'coins', delta_coins, 'gems', delta_gems, 'reason', reason, 'at', created_at) order by id desc)
    from (select * from public.wallet_ledger where user_id = v_uid order by id desc limit v_lim) t
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.wallet_history(int) from public, anon;
grant execute on function public.wallet_history(int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611110002_wallet_b2_server.sql
-- ---------------------------------------------------------------------------
-- Dompet server, TAHAP B2 (sisi server). Terapkan SETELAH 202611110001_wallet_b1.sql.
--
-- Isi:
--   1. item_catalog  : harga & aturan item di SERVER (disalin dari game/assets/js/item-catalog.js lewat
--                      game/tools/wallet/gen-item-seed.js; klien tidak bisa menentukan harga).
--   2. player_inventory + buy_item(item_id) + inventory_get() : beli di toko, saldo & inventory SATU transaksi.
--   3. claim_boss_reward(room_id): hadiah boss ke PEMENANG sebenarnya (bukan host), sekali per room, batas harian.
--   4. claim_achievement: reward kini juga masuk dompet server (idempoten per bintang).
--
-- PENTING (jangan dicampur): klien MASIH memakai saldo lokal (PlayerData) sampai tahap B2c memasangnya.
-- Selama itu dompet server terisi (achievement, boss) tetapi belum dibaca klien. Saat klien beralih ke saldo server,
-- panggilan PD.addCurrency lokal untuk achievement WAJIB dihentikan agar tidak dihitung dua kali.
-- Batas kepercayaan: pemenang room diambil dari game_state yang ditulis HOST (sampai tahap C: validasi server),
-- karena itu hadiah boss dibatasi per hari. BUKAN anti-cheat penuh.

-- ============ 1. Katalog item di server ============
create table if not exists public.item_catalog (
  id          text primary key,
  kind        text not null,
  price_coins integer check (price_coins is null or price_coins > 0),
  starter     boolean not null default false,
  stackable   boolean not null default false
);
alter table public.item_catalog enable row level security;
revoke all on public.item_catalog from anon, authenticated;

-- BEGIN CATALOG SEED (dibuat oleh game/tools/wallet/gen-item-seed.js; jangan edit tangan)
insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('aura.amethyst', 'aura', 15000, false, false),
  ('aura.celestial', 'aura', null, false, false),
  ('aura.dragon', 'aura', null, false, false),
  ('aura.electric', 'aura', 5000, false, false),
  ('aura.emerald', 'aura', 5000, false, false),
  ('aura.ender', 'aura', 15000, false, false),
  ('aura.flame', 'aura', 2000, false, false),
  ('aura.frost', 'aura', 2000, false, false),
  ('aura.nature', 'aura', 600, false, false),
  ('aura.nether', 'aura', 15000, false, false),
  ('aura.ocean', 'aura', 15000, false, false),
  ('aura.sculk', 'aura', null, false, false),
  ('aura.shadow', 'aura', null, false, false),
  ('aura.solar', 'aura', null, false, false),
  ('aura.stone', 'aura', 600, false, false),
  ('blaze_core', 'powerup', 400, false, true),
  ('diamond_sword', 'powerup', 250, false, true),
  ('dice.amethyst', 'dice', 30000, false, false),
  ('dice.copper', 'dice', 1500, false, false),
  ('dice.diamond', 'dice', 30000, false, false),
  ('dice.dragon', 'dice', null, false, false),
  ('dice.emas', 'dice', 9000, false, false),
  ('dice.emerald', 'dice', 30000, false, false),
  ('dice.ender', 'dice', null, false, false),
  ('dice.frost', 'dice', null, false, false),
  ('dice.iron', 'dice', 1500, false, false),
  ('dice.klasik', 'dice', null, true, false),
  ('dice.lapis', 'dice', 9000, false, false),
  ('dice.magma', 'dice', null, false, false),
  ('dice.matrix', 'dice', 30000, false, false),
  ('dice.netherite', 'dice', null, false, false),
  ('dice.obsidian', 'dice', 30000, false, false),
  ('dice.prismarine', 'dice', null, false, false),
  ('dice.quartz', 'dice', null, false, false),
  ('dice.redstone', 'dice', 30000, false, false),
  ('dice.rumput', 'dice', 500, false, false),
  ('dice.sculk', 'dice', null, false, false),
  ('dice.stone', 'dice', 500, false, false),
  ('dice.tnt', 'dice', 1500, false, false),
  ('dice.void', 'dice', null, false, false),
  ('dice.wood', 'dice', 500, false, false),
  ('dragon_crystal', 'powerup', 800, false, true),
  ('feather', 'powerup', 80, false, true),
  ('fire_charge', 'powerup', 120, false, true),
  ('frame.amethyst', 'frame', 12000, false, false),
  ('frame.batusenja', 'frame', null, false, false),
  ('frame.batutua', 'frame', null, false, false),
  ('frame.bayanganender', 'frame', null, false, false),
  ('frame.bintangsafir', 'frame', null, false, false),
  ('frame.celestial', 'frame', null, false, false),
  ('frame.copper', 'frame', 1500, false, false),
  ('frame.cosmic', 'frame', null, false, false),
  ('frame.default', 'frame', null, true, false),
  ('frame.diamond', 'frame', 9000, false, false),
  ('frame.dragon', 'frame', null, false, false),
  ('frame.emasrubi', 'frame', null, false, false),
  ('frame.ender', 'frame', null, false, false),
  ('frame.gold', 'frame', 6000, false, false),
  ('frame.hutanzamrud', 'frame', null, false, false),
  ('frame.iron', 'frame', 2500, false, false),
  ('frame.kristalsafir', 'frame', null, false, false),
  ('frame.mahkotarubi', 'frame', null, false, false),
  ('frame.nagaapi', 'frame', null, false, false),
  ('frame.nether', 'frame', 20000, false, false),
  ('frame.peraksayap', 'frame', null, false, false),
  ('frame.perunggu', 'frame', null, false, false),
  ('frame.phoenix', 'frame', null, false, false),
  ('frame.rubikerajaan', 'frame', null, false, false),
  ('frame.sayapsurgawi', 'frame', null, false, false),
  ('frame.stone', 'frame', 500, false, false),
  ('frame.storm', 'frame', null, false, false),
  ('frame.tembagaukir', 'frame', null, false, false),
  ('frame.zamrudrambat', 'frame', null, false, false),
  ('gear.acc.beard', 'gear', 100, false, false),
  ('gear.acc.belt', 'gear', 80, false, false),
  ('gear.acc.bow', 'gear', 80, false, false),
  ('gear.acc.earrings', 'gear', 150, false, false),
  ('gear.acc.glasses', 'gear', 120, false, false),
  ('gear.acc.gloves', 'gear', 100, false, false),
  ('gear.acc.goggles', 'gear', 200, false, false),
  ('gear.acc.mustache', 'gear', 80, false, false),
  ('gear.acc.necklace', 'gear', 200, false, false),
  ('gear.acc.pack', 'gear', 150, false, false),
  ('gear.acc.purse', 'gear', 150, false, false),
  ('gear.acc.scarf', 'gear', 100, false, false),
  ('gear.boots.cloth', 'gear', 60, false, false),
  ('gear.boots.flat', 'gear', 80, false, false),
  ('gear.boots.knee', 'gear', 150, false, false),
  ('gear.boots.mahkota', 'gear', null, false, false),
  ('gear.boots.mary', 'gear', null, true, false),
  ('gear.boots.none', 'gear', null, true, false),
  ('gear.boots.rajablok', 'gear', null, false, false),
  ('gear.boots.rival', 'gear', null, false, false),
  ('gear.boots.sandal', 'gear', 60, false, false),
  ('gear.boots.shoes', 'gear', null, true, false),
  ('gear.boots.shuri', 'gear', null, false, false),
  ('gear.boots.tall', 'gear', 120, false, false),
  ('gear.cape.long', 'gear', 400, false, false),
  ('gear.cape.mahkota', 'gear', null, false, false),
  ('gear.cape.rajablok', 'gear', null, false, false),
  ('gear.cape.rival', 'gear', null, false, false),
  ('gear.cape.short', 'gear', 250, false, false),
  ('gear.cape.shuri', 'gear', null, false, false),
  ('gear.cape.wings', 'gear', 900, false, false),
  ('gear.chest.bodice', 'gear', 300, false, false),
  ('gear.chest.leather', 'gear', 350, false, false),
  ('gear.chest.mahkota', 'gear', null, false, false),
  ('gear.chest.plate', 'gear', 700, false, false),
  ('gear.chest.rajablok', 'gear', null, false, false),
  ('gear.chest.rival', 'gear', null, false, false),
  ('gear.chest.shuri', 'gear', null, false, false),
  ('gear.chest.valk', 'gear', 800, false, false),
  ('gear.eyes.mahkota', 'gear', null, false, false),
  ('gear.eyes.rajablok', 'gear', null, false, false),
  ('gear.eyes.rival', 'gear', null, false, false),
  ('gear.eyes.shuri', 'gear', null, false, false),
  ('gear.hair.mahkota', 'gear', null, false, false),
  ('gear.hair.rajablok', 'gear', null, false, false),
  ('gear.hair.rival', 'gear', null, false, false),
  ('gear.hair.shuri', 'gear', null, false, false),
  ('gear.helm.beret', 'gear', 150, false, false),
  ('gear.helm.crown', 'gear', 900, false, false),
  ('gear.helm.flowers', 'gear', 250, false, false),
  ('gear.helm.knight', 'gear', 400, false, false),
  ('gear.helm.mahkota', 'gear', null, false, false),
  ('gear.helm.rajablok', 'gear', null, false, false),
  ('gear.helm.ribbon', 'gear', 150, false, false),
  ('gear.helm.rival', 'gear', null, false, false),
  ('gear.helm.shuri', 'gear', null, false, false),
  ('gear.helm.straw', 'gear', 120, false, false),
  ('gear.helm.tiara', 'gear', 600, false, false),
  ('gear.helm.wizard', 'gear', 300, false, false),
  ('gear.legs.bare', 'gear', null, true, false),
  ('gear.legs.formal', 'gear', 250, false, false),
  ('gear.legs.lskirt', 'gear', 150, false, false),
  ('gear.legs.mahkota', 'gear', null, false, false),
  ('gear.legs.pants', 'gear', null, true, false),
  ('gear.legs.rajablok', 'gear', null, false, false),
  ('gear.legs.rival', 'gear', null, false, false),
  ('gear.legs.shorts', 'gear', 80, false, false),
  ('gear.legs.shuri', 'gear', null, false, false),
  ('gear.legs.skirt', 'gear', null, true, false),
  ('gear.legs.tights', 'gear', 100, false, false),
  ('gear.shoulder.gem', 'gear', 500, false, false),
  ('gear.shoulder.leather', 'gear', 200, false, false),
  ('gear.shoulder.mahkota', 'gear', null, false, false),
  ('gear.shoulder.pad', 'gear', 350, false, false),
  ('gear.shoulder.rajablok', 'gear', null, false, false),
  ('gear.shoulder.rival', 'gear', null, false, false),
  ('gear.shoulder.ruffle', 'gear', 250, false, false),
  ('gear.shoulder.shuri', 'gear', null, false, false),
  ('gear.shoulder.spiked', 'gear', 450, false, false),
  ('gear.top.blouse', 'gear', null, true, false),
  ('gear.top.cardigan', 'gear', 200, false, false),
  ('gear.top.coat', 'gear', 400, false, false),
  ('gear.top.dress', 'gear', 300, false, false),
  ('gear.top.mahkota', 'gear', null, false, false),
  ('gear.top.overall', 'gear', 150, false, false),
  ('gear.top.rajablok', 'gear', null, false, false),
  ('gear.top.rival', 'gear', null, false, false),
  ('gear.top.robe', 'gear', 350, false, false),
  ('gear.top.shuri', 'gear', null, false, false),
  ('gear.top.sundress', 'gear', 200, false, false),
  ('gear.top.tee', 'gear', null, true, false),
  ('gear.top.tunic', 'gear', 120, false, false),
  ('gear.top.vest', 'gear', 150, false, false),
  ('gear.weapon.axe', 'gear', 450, false, false),
  ('gear.weapon.mahkota', 'gear', null, false, false),
  ('gear.weapon.parasol', 'gear', 200, false, false),
  ('gear.weapon.rajablok', 'gear', null, false, false),
  ('gear.weapon.rapier', 'gear', 450, false, false),
  ('gear.weapon.rival', 'gear', null, false, false),
  ('gear.weapon.shuri', 'gear', null, false, false),
  ('gear.weapon.staff', 'gear', 350, false, false),
  ('gear.weapon.sword', 'gear', 300, false, false),
  ('gear.weapon.wand', 'gear', 300, false, false),
  ('golden_apple', 'powerup', 200, false, true),
  ('grass', 'powerup', 100, false, true),
  ('ice_crystal', 'powerup', 250, false, true),
  ('nether_star', 'powerup', 1000, false, true),
  ('netherite_sword', 'powerup', 450, false, true),
  ('pet.arcane_owl', 'pet', 60000, false, false),
  ('pet.celestial_kitsune', 'pet', null, false, false),
  ('pet.copper_golem', 'pet', 9000, false, false),
  ('pet.crystal_axolotl', 'pet', 25000, false, false),
  ('pet.forest_pup', 'pet', 3000, false, false),
  ('pet.inferno_dragon', 'pet', null, false, false),
  ('pet.storm_wolf', 'pet', null, false, false),
  ('potion_even', 'powerup', 60, false, true),
  ('potion_odd', 'powerup', 60, false, true),
  ('skin.alex', 'skin', null, true, false),
  ('skin.creeper', 'skin', null, true, false),
  ('skin.ender', 'skin', 700, false, false),
  ('skin.rajablok', 'skin', 700, false, false),
  ('skin.shuri', 'skin', 700, false, false),
  ('skin.skeleton', 'skin', 300, false, false),
  ('skin.steve', 'skin', null, true, false),
  ('skin.zombie', 'skin', null, true, false),
  ('sword', 'powerup', 120, false, true),
  ('theme.minecraft', 'theme', null, true, false),
  ('theme.nether', 'theme', null, false, false),
  ('tnt', 'powerup', 150, false, true),
  ('totem', 'powerup', 200, false, true),
  ('trident', 'powerup', 600, false, true),
  ('wooden_shield', 'powerup', 90, false, true)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;
-- END CATALOG SEED

-- ============ 2. Inventory + beli ============
create table if not exists public.player_inventory (
  user_id     uuid not null references auth.users(id) on delete cascade,
  item_id     text not null references public.item_catalog(id),
  qty         integer not null default 1 check (qty >= 1),
  acquired_at timestamptz not null default now(),
  primary key (user_id, item_id)
);
alter table public.player_inventory enable row level security;
revoke all on public.player_inventory from anon, authenticated;

-- Dapat dibeli bila harga > 0 dan bukan item starter (sama dengan PlayerData.purchase di klien).
create or replace function public.buy_item(p_item_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid  uuid := auth.uid();
  v_it   public.item_catalog;
  v_res  jsonb;
  v_have int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_it from public.item_catalog where id = p_item_id;
  if not found or v_it.starter or v_it.price_coins is null then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;   -- serialisasi: tidak ada beli ganda/balapan

  select qty into v_have from public.player_inventory where user_id = v_uid and item_id = p_item_id;
  if v_have is not null and not v_it.stackable then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
  end if;

  begin
    v_res := public._wallet_apply(v_uid, -v_it.price_coins, 0, 'buy',
               case when v_it.stackable then p_item_id || '#' || (coalesce(v_have, 0) + 1) else p_item_id end);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then
      return jsonb_build_object('ok', false, 'reason', 'saldo-kurang',
        'kurang', v_it.price_coins - (select coins from public.player_wallet where user_id = v_uid));
    end if;
    raise;
  end;
  if (v_res ->> 'duplicate')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
  end if;

  insert into public.player_inventory(user_id, item_id) values (v_uid, p_item_id)
    on conflict (user_id, item_id) do update set qty = public.player_inventory.qty + 1;
  return jsonb_build_object('ok', true, 'item', p_item_id, 'spent', v_it.price_coins,
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.buy_item(text) from public, anon;
grant execute on function public.buy_item(text) to authenticated;

create or replace function public.inventory_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', item_id, 'qty', qty, 'at', acquired_at) order by acquired_at, item_id)
                   from public.player_inventory where user_id = v_uid), '[]'::jsonb);
end;
$$;
revoke all on function public.inventory_get() from public, anon;
grant execute on function public.inventory_get() to authenticated;

-- ============ 3. Hadiah boss ke pemenang ============
create or replace function public.claim_boss_reward(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_coins constant bigint := 500;   -- = Config.DRAGON_REWARD di klien
  c_gems  constant bigint := 10;
  c_daily constant int    := 10;    -- batas hadiah boss per akun per hari (UTC); menahan farming lewat room palsu
  v_uid    uuid := auth.uid();
  v_room   public.game_rooms;
  v_widx   int;
  v_winner text;
  v_n      int;
  v_res    jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id;
  if v_room.status <> 'finished' then return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); end if;
  v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                 then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
  v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
  if v_winner is null then return jsonb_build_object('ok', false, 'reason', 'no_result'); end if;
  if v_winner <> v_uid::text then return jsonb_build_object('ok', false, 'reason', 'not_winner'); end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select count(*) into v_n from public.wallet_ledger
    where user_id = v_uid and reason = 'boss' and created_at >= date_trunc('day', now() at time zone 'utc') at time zone 'utc';
  if v_n >= c_daily then return jsonb_build_object('ok', false, 'reason', 'daily_cap'); end if;

  v_res := public._wallet_apply(v_uid, c_coins, c_gems, 'boss', p_room_id::text);
  return v_res || jsonb_build_object('reward_coins', c_coins, 'reward_gems', c_gems);
end;
$$;
revoke all on function public.claim_boss_reward(uuid) from public, anon;
grant execute on function public.claim_boss_reward(uuid) to authenticated;

-- ============ 4. claim_achievement -> dompet server ============
-- Sama dengan versi 202611090001 + reward dikreditkan ke dompet server (ref per jumlah bintang yang diklaim).
create or replace function public.claim_achievement(p_id text, p_client_value bigint default null)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid   uuid := auth.uid();
  v_def   public.achievement_defs;
  v_s     public.player_stats;
  v_val   bigint;
  v_stars int;
  v_cl    int;
  v_coins int := 0;
  v_gems  int := 0;
  v_w     jsonb;
  i int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_def from public.achievement_defs where id = p_id;
  if not found then raise exception 'BAD_ACHIEVEMENT'; end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid;

  v_val := case when v_def.source = 'client'
                then least(greatest(coalesce(p_client_value, 0), 0), v_def.tiers[3])
                else public.player_stat_value(v_s, v_def.stat) end;
  select count(*) into v_stars from unnest(v_def.tiers) t where v_val >= t;

  insert into public.player_achievement_claims(user_id, achievement_id) values (v_uid, p_id)
    on conflict do nothing;
  select claimed into v_cl from public.player_achievement_claims
    where user_id = v_uid and achievement_id = p_id for update;

  if v_cl >= v_stars then
    return jsonb_build_object('ok', false, 'reason', 'nothing_to_claim', 'stars', v_stars, 'claimed', v_cl);
  end if;

  for i in (v_cl + 1)..v_stars loop
    v_coins := v_coins + v_def.reward_coins[i];
    v_gems  := v_gems  + v_def.reward_gems[i];
  end loop;

  update public.player_achievement_claims set claimed = v_stars, updated_at = now()
    where user_id = v_uid and achievement_id = p_id;

  perform public._wallet_ensure(v_uid);
  v_w := public._wallet_apply(v_uid, v_coins, v_gems, 'achievement', p_id || ':' || v_cl || '-' || v_stars);

  return jsonb_build_object('ok', true, 'stars', v_stars, 'claimed', v_stars, 'coins', v_coins, 'gems', v_gems,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.claim_achievement(text, bigint) from public, anon;
grant execute on function public.claim_achievement(text, bigint) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611110003_wallet_b3_daily_quest_exchange.sql
-- ---------------------------------------------------------------------------
-- Dompet server, TAHAP B3 (HANYA SERVER, klien belum disentuh). Terapkan SETELAH 202611110002_wallet_b2_server.sql.
--
-- Isi:
--   1. Hari server tetap WIB (Asia/Jakarta): _wib_today(). Tanggal TIDAK pernah diterima dari klien.
--   2. Daily reward 7 hari: player_daily_reward + daily_reward_get() + claim_daily_reward(). Tabel hadiah ada di server.
--   3. Misi harian: player_quest + quest_get/quest_track/quest_claim/quest_claim_all/quest_claim_bonus. Nominal di server.
--   4. Tukar gem -> koin dengan paket tetap: exchange_gems(pack). (Pengganti PD.addCurrency lokal di shop/profile/
--      leaderboard/inventory yang kodenya berlabel mock tetapi berjalan.)
--
-- "Hadiahkan item ke teman" TIDAK punya RPC: temannya palsu (Budi/Sari/Rafi/Nina), jadi dimatikan di klien untuk akun login.
--
-- PENTING (jangan dicampur): klien MASIH memakai saldo lokal sampai B5. Selama itu dompet server terisi tapi belum dibaca.
-- Saat B5, SEMUA jalur pemasukan/pengeluaran lokal pindah sekaligus (daily, misi, tukar gem, achievement, boss, toko);
-- memindahkan sebagian saja = hadiah hilang (saldo lokal ditimpa) atau terhitung dua kali.
-- Batas kepercayaan: progres misi 'play'/'win' dilaporkan klien (lawan CPU tidak bisa diverifikasi). Kerugian dibatasi
-- oleh tujuan misi (maks 375 koin/hari lewat nominal server); pembatasan lebih ketat = B4.

-- ============ 1. Hari server (WIB) ============
create or replace function public._wib_today() returns date
language sql stable as $$ select (now() at time zone 'Asia/Jakarta')::date $$;
revoke all on function public._wib_today() from public, anon, authenticated;

create or replace function public._secs_to_wib_reset() returns int
language sql stable as $$
  select ceil(extract(epoch from
    (date_trunc('day', now() at time zone 'Asia/Jakarta') + interval '1 day') - (now() at time zone 'Asia/Jakarta')))::int
$$;
revoke all on function public._secs_to_wib_reset() from public, anon, authenticated;

-- ============ 2. Daily reward ============
create table if not exists public.player_daily_reward (
  user_id         uuid primary key references auth.users(id) on delete cascade,
  claimed         int  not null default 0 check (claimed between 0 and 7),   -- hari yang sudah diklaim di putaran ini
  last_claim_date date,                                                      -- tanggal WIB klaim terakhir (DATE, bukan timestamp)
  box             int  not null default 0 check (box >= 0),                  -- Mystery Box (hari 3); belum ada konsumen di klien
  updated_at      timestamptz not null default now()
);
alter table public.player_daily_reward enable row level security;
revoke all on public.player_daily_reward from anon, authenticated;

-- Hari putaran yang sah SEKARANG (tanpa menulis). Sama dengan sync() di dailyreward.html, tetapi pakai jam server.
create or replace function public._daily_effective_claimed(p_claimed int, p_last date) returns int
language sql stable as $$
  select case when p_last is null then 0
              when public._wib_today() - p_last > 1 or p_claimed >= 7 then 0   -- lewat sehari / putaran selesai -> mulai Hari 1
              else p_claimed end
$$;
revoke all on function public._daily_effective_claimed(int, date) from public, anon, authenticated;

create or replace function public.daily_reward_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_r public.player_daily_reward; v_today date := public._wib_today(); v_eff int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_r from public.player_daily_reward where user_id = v_uid;
  if not found then v_r.claimed := 0; v_r.last_claim_date := null; v_r.box := 0; end if;
  v_eff := public._daily_effective_claimed(v_r.claimed, v_r.last_claim_date);
  return jsonb_build_object(
    'claimed', case when v_r.last_claim_date = v_today then v_r.claimed else v_eff end,  -- jumlah hari yang tampak diklaim
    'claimed_today', coalesce(v_r.last_claim_date = v_today, false),
    'next_day', case when v_r.last_claim_date = v_today then null else v_eff + 1 end,     -- 1..7, null bila sudah klaim hari ini
    'today', v_today, 'tz', 'Asia/Jakarta', 'seconds_to_reset', public._secs_to_wib_reset(), 'box', v_r.box);
end;
$$;
revoke all on function public.daily_reward_get() from public, anon;
grant execute on function public.daily_reward_get() to authenticated;

-- Tabel hadiah (= array R di dailyreward.html):
--   1: 50 gem | 2: 1000 koin | 3: Mystery Box | 4: dice.rumput (duplikat -> 100 koin) | 5: dice.emas (dup -> 300 koin)
--   6: 2000 koin | 7: skin.ender (dup -> 100 gem)
create or replace function public.claim_daily_reward() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid   uuid := auth.uid();
  v_today date := public._wib_today();
  v_r     public.player_daily_reward;
  v_idx   int;
  v_dc    bigint := 0;
  v_dg    bigint := 0;
  v_item  text;
  v_type  text;
  v_dup   boolean := false;
  v_res   jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;    -- serialisasi klaim per akun
  insert into public.player_daily_reward(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_r from public.player_daily_reward where user_id = v_uid for update;

  if v_r.last_claim_date = v_today then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim', 'seconds_to_reset', public._secs_to_wib_reset());
  end if;

  v_idx := public._daily_effective_claimed(v_r.claimed, v_r.last_claim_date);   -- 0..6

  case v_idx
    when 0 then v_type := 'gem';  v_dg := 50;
    when 1 then v_type := 'coin'; v_dc := 1000;
    when 2 then v_type := 'box';
    when 3 then v_type := 'dice'; v_item := 'dice.rumput';
    when 4 then v_type := 'dice'; v_item := 'dice.emas';
    when 5 then v_type := 'coin'; v_dc := 2000;
    else        v_type := 'skin'; v_item := 'skin.ender';
  end case;

  if v_item is not null then
    v_dup := exists (select 1 from public.player_inventory where user_id = v_uid and item_id = v_item);
    if v_dup then
      case v_item when 'dice.rumput' then v_dc := 100; when 'dice.emas' then v_dc := 300; else v_dg := 100; end case;
    end if;
  end if;

  -- Kunci idempoten per tanggal WIB: klaim kedua di hari yang sama tidak mungkin, walau logika streak salah.
  v_res := public._wallet_apply(v_uid, v_dc, v_dg, 'daily', v_today::text);
  if (v_res ->> 'duplicate')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim', 'seconds_to_reset', public._secs_to_wib_reset());
  end if;

  if v_item is not null and not v_dup then
    insert into public.player_inventory(user_id, item_id) values (v_uid, v_item) on conflict (user_id, item_id) do nothing;
  end if;

  update public.player_daily_reward
     set claimed = v_idx + 1, last_claim_date = v_today, box = box + (case when v_type = 'box' then 1 else 0 end),
         updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'day', v_idx + 1, 'type', v_type, 'item', v_item, 'duplicate', v_dup,
                            'coins', v_dc, 'gems', v_dg, 'box', v_type = 'box',
                            'wallet_coins', (v_res ->> 'coins')::bigint, 'wallet_gems', (v_res ->> 'gems')::bigint,
                            'seconds_to_reset', public._secs_to_wib_reset());
end;
$$;
revoke all on function public.claim_daily_reward() from public, anon;
grant execute on function public.claim_daily_reward() to authenticated;

-- ============ 3. Misi harian (reset 00.00 WIB, sama dengan daily reward) ============
create table if not exists public.player_quest (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  day        date not null,
  prog_login int  not null default 0 check (prog_login between 0 and 1),
  prog_play  int  not null default 0 check (prog_play  between 0 and 1),
  prog_win   int  not null default 0 check (prog_win   between 0 and 3),
  claimed    text[] not null default '{}',
  bonus      boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.player_quest enable row level security;
revoke all on public.player_quest from anon, authenticated;

-- Pastikan baris ada, reset bila hari WIB berganti, kunci baris. Dipanggil di awal tiap RPC misi.
create or replace function public._quest_roll(p_user uuid) returns public.player_quest
language plpgsql security definer set search_path = public as $$
declare v_q public.player_quest; v_today date := public._wib_today();
begin
  insert into public.player_quest(user_id, day) values (p_user, v_today) on conflict (user_id) do nothing;
  update public.player_quest
     set day = v_today, prog_login = 0, prog_play = 0, prog_win = 0, claimed = '{}', bonus = false, updated_at = now()
   where user_id = p_user and day <> v_today;
  select * into v_q from public.player_quest where user_id = p_user for update;
  return v_q;
end;
$$;
revoke all on function public._quest_roll(uuid) from public, anon, authenticated;

create or replace function public._quest_json(p_q public.player_quest) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'day', p_q.day, 'seconds_to_reset', public._secs_to_wib_reset(),
    'quests', jsonb_build_array(
      jsonb_build_object('id','login','goal',1,'reward',50,  'progress',p_q.prog_login,
        'status', case when 'login' = any(p_q.claimed) then 'claimed' when p_q.prog_login >= 1 then 'ready' else 'todo' end),
      jsonb_build_object('id','play', 'goal',1,'reward',75,  'progress',p_q.prog_play,
        'status', case when 'play'  = any(p_q.claimed) then 'claimed' when p_q.prog_play  >= 1 then 'ready' else 'todo' end),
      jsonb_build_object('id','win',  'goal',3,'reward',150, 'progress',p_q.prog_win,
        'status', case when 'win'   = any(p_q.claimed) then 'claimed' when p_q.prog_win   >= 3 then 'ready' else 'todo' end)),
    'bonus', jsonb_build_object('reward', 100,
      'status', case when p_q.bonus then 'claimed'
                     when p_q.claimed @> array['login','play','win'] then 'ready' else 'locked' end))
$$;
revoke all on function public._quest_json(public.player_quest) from public, anon, authenticated;

create or replace function public.quest_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_q public.player_quest;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  v_q := public._quest_roll(v_uid);
  return public._quest_json(v_q);
end;
$$;
revoke all on function public.quest_get() from public, anon;
grant execute on function public.quest_get() to authenticated;

-- Klien hanya menyebut JENIS kejadian; progres naik 1 dan dibatasi tujuan. 'win' juga menghitung sebagai 'play' (sama dgn klien lama).
create or replace function public.quest_track(p_type text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_q public.player_quest;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_type not in ('login', 'play', 'win') then raise exception 'BAD_QUEST_TYPE'; end if;
  v_q := public._quest_roll(v_uid);
  update public.player_quest set
    prog_login = case when p_type = 'login' then 1 else prog_login end,
    prog_play  = case when p_type in ('play', 'win') then 1 else prog_play end,
    prog_win   = case when p_type = 'win' then least(prog_win + 1, 3) else prog_win end,
    updated_at = now()
  where user_id = v_uid
  returning * into v_q;
  return public._quest_json(v_q);
end;
$$;
revoke all on function public.quest_track(text) from public, anon;
grant execute on function public.quest_track(text) to authenticated;

-- Klaim satu misi. Idempoten: ref = tanggal:id (klaim kedua -> ditolak).
create or replace function public.quest_claim(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_q public.player_quest; v_reward bigint; v_ready boolean; v_w jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_id not in ('login', 'play', 'win') then raise exception 'BAD_QUEST_ID'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);

  if p_id = any(v_q.claimed) then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  v_ready := case p_id when 'login' then v_q.prog_login >= 1 when 'play' then v_q.prog_play >= 1 else v_q.prog_win >= 3 end;
  if not v_ready then return jsonb_build_object('ok', false, 'reason', 'belum-selesai'); end if;
  v_reward := case p_id when 'login' then 50 when 'play' then 75 else 150 end;

  v_w := public._wallet_apply(v_uid, v_reward, 0, 'quest', v_q.day::text || ':' || p_id);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  update public.player_quest set claimed = array_append(claimed, p_id), updated_at = now() where user_id = v_uid;
  return jsonb_build_object('ok', true, 'id', p_id, 'coins', v_reward,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.quest_claim(text) from public, anon;
grant execute on function public.quest_claim(text) to authenticated;

-- Klaim semua misi yang siap (setara UT.Quest.claimAll).
create or replace function public.quest_claim_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_q public.player_quest; v_id text; v_reward bigint; v_sum bigint := 0; v_n int := 0;
  v_w jsonb; v_ready boolean;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);

  foreach v_id in array array['login', 'play', 'win'] loop
    continue when v_id = any(v_q.claimed);
    v_ready := case v_id when 'login' then v_q.prog_login >= 1 when 'play' then v_q.prog_play >= 1 else v_q.prog_win >= 3 end;
    continue when not v_ready;
    v_reward := case v_id when 'login' then 50 when 'play' then 75 else 150 end;
    v_w := public._wallet_apply(v_uid, v_reward, 0, 'quest', v_q.day::text || ':' || v_id);
    if not (v_w ->> 'duplicate')::boolean then
      v_sum := v_sum + v_reward; v_n := v_n + 1;
      update public.player_quest set claimed = array_append(claimed, v_id), updated_at = now() where user_id = v_uid;
    end if;
  end loop;

  if v_n = 0 then return jsonb_build_object('ok', false, 'reason', 'tidak-ada-yang-siap'); end if;
  return jsonb_build_object('ok', true, 'count', v_n, 'coins', v_sum,
                            'wallet_coins', (select coins from public.player_wallet where user_id = v_uid),
                            'wallet_gems',  (select gems  from public.player_wallet where user_id = v_uid));
end;
$$;
revoke all on function public.quest_claim_all() from public, anon;
grant execute on function public.quest_claim_all() to authenticated;

create or replace function public.quest_claim_bonus() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_q public.player_quest; v_w jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);

  if v_q.bonus then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  if not (v_q.claimed @> array['login', 'play', 'win']) then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;

  v_w := public._wallet_apply(v_uid, 100, 0, 'quest_bonus', v_q.day::text);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  update public.player_quest set bonus = true, updated_at = now() where user_id = v_uid;
  return jsonb_build_object('ok', true, 'coins', 100,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.quest_claim_bonus() from public, anon;
grant execute on function public.quest_claim_bonus() to authenticated;

-- ============ 4. Tukar gem -> koin (paket tetap) ============
--   paket 0: 10 gem -> 500 koin | 1: 40 -> 2.500 | 2: 120 -> 10.000   (sama dengan packs di shop/profile/leaderboard/inventory)
-- Bisa diulang, jadi ref_key = nomor urut penukaran (aman karena baris dompet dikunci).
create or replace function public.exchange_gems(p_pack int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_gems  constant bigint[] := array[10, 40, 120];
  c_coins constant bigint[] := array[500, 2500, 10000];
  v_uid uuid := auth.uid(); v_n int; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_pack is null or p_pack < 0 or p_pack > 2 then return jsonb_build_object('ok', false, 'reason', 'paket-tidak-valid'); end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select count(*) + 1 into v_n from public.wallet_ledger where user_id = v_uid and reason = 'exchange';

  begin
    v_res := public._wallet_apply(v_uid, c_coins[p_pack + 1], -c_gems[p_pack + 1], 'exchange', 'ex#' || v_n);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_GEMS' then
      return jsonb_build_object('ok', false, 'reason', 'gem-kurang',
        'kurang', c_gems[p_pack + 1] - (select gems from public.player_wallet where user_id = v_uid));
    end if;
    raise;
  end;
  return jsonb_build_object('ok', true, 'pack', p_pack, 'spent_gems', c_gems[p_pack + 1], 'got_coins', c_coins[p_pack + 1],
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.exchange_gems(int) from public, anon;
grant execute on function public.exchange_gems(int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611110004_wallet_b4_caps.sql
-- ---------------------------------------------------------------------------
-- Dompet server, TAHAP B4 (HANYA SERVER, klien belum disentuh). Terapkan SETELAH 202611110003_wallet_b3_daily_quest_exchange.sql.
--
-- Tujuan: hadiah yang TIDAK bisa diverifikasi server (game jalan di browser) diberi batas harian per akun, supaya
-- skrip/devtools tidak bisa mencetak koin tanpa batas. Hari = WIB (Asia/Jakarta), sama dengan daily reward & misi.
--
-- Isi:
--   1. claim_cpu_boss_reward(token): hadiah mengalahkan boss di match lawan CPU (500 koin + 10 gem, = Config.DRAGON_REWARD).
--      Satu klaim per token match (idempoten), maks 5 per hari WIB, jarak antar klaim minimal 180 detik
--      (satu match penuh dengan fase boss makin lama dari itu; lihat game/doc/BALANCE_DURASI_BOSS.md).
--   2. claim_boss_reward (B2, match online) dipindah ke hari WIB; batas 10/hari tetap.
--   3. reward_caps_get(): sisa jatah hari ini + hitung mundur reset, untuk UI.
--
-- Chest BUKAN sumber pemasukan: CHEST_POOL aktif (game/gameplay/config.js) tidak punya entri koin/XP/gem, dan tidak ada
-- penimpaan lain di repo. Cabang 'coin'/'xp'/'gems' di applyChestReward (gameplay.html) hanyalah kode mati, jadi tidak ada
-- RPC chest. Di B5 cabang itu harus tidak memanggil PD.grant untuk akun login, supaya config yang berubah nanti tidak
-- membuka celah baru.
--
-- Batas kepercayaan: ini membatasi kerugian, BUKAN anti-cheat. Pemain nakal tetap bisa mengklaim sampai batas harian
-- (maks 5 x 500 koin + 5 x 10 gem lawan CPU). Validasi penuh = tahap C. Batas (c_daily, c_gap_secs) ada di fungsi; ubah di sana.

create or replace function public._wib_day_start() returns timestamptz
language sql stable as $$
  select date_trunc('day', now() at time zone 'Asia/Jakarta') at time zone 'Asia/Jakarta'
$$;
revoke all on function public._wib_day_start() from public, anon, authenticated;

-- ============ 1. Hadiah boss lawan CPU ============
create or replace function public.claim_cpu_boss_reward(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_coins    constant bigint := 500;   -- = Config.DRAGON_REWARD.coins di klien
  c_gems     constant bigint := 10;    -- = Config.DRAGON_REWARD.gems
  c_daily    constant int    := 5;     -- batas klaim per akun per hari WIB
  c_gap_secs constant int    := 180;   -- jarak minimal antar klaim
  v_uid   uuid := auth.uid();
  v_start timestamptz := public._wib_day_start();
  v_n     int;
  v_last  timestamptz;
  v_wait  int;
  v_res   jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{8,64}$' then
    return jsonb_build_object('ok', false, 'reason', 'token-tidak-valid');
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;      -- serialisasi: cap tidak bisa dilompati paralel

  -- Token yang sama = klaim yang sama (cek lebih dulu agar kirim ulang tidak dikira "terlalu cepat").
  if exists (select 1 from public.wallet_ledger where user_id = v_uid and reason = 'boss_cpu' and ref_key = p_token) then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim');
  end if;

  select count(*), max(created_at) into v_n, v_last
    from public.wallet_ledger where user_id = v_uid and reason = 'boss_cpu' and created_at >= v_start;
  if v_n >= c_daily then
    return jsonb_build_object('ok', false, 'reason', 'daily_cap', 'cap', c_daily, 'seconds_to_reset', public._secs_to_wib_reset());
  end if;
  if v_last is not null and now() < v_last + make_interval(secs => c_gap_secs) then
    v_wait := ceil(extract(epoch from (v_last + make_interval(secs => c_gap_secs)) - now()))::int;
    return jsonb_build_object('ok', false, 'reason', 'terlalu-cepat', 'tunggu_detik', v_wait);
  end if;

  v_res := public._wallet_apply(v_uid, c_coins, c_gems, 'boss_cpu', p_token);
  return v_res || jsonb_build_object('reward_coins', c_coins, 'reward_gems', c_gems, 'sisa_hari_ini', c_daily - v_n - 1);
end;
$$;
revoke all on function public.claim_cpu_boss_reward(text) from public, anon;
grant execute on function public.claim_cpu_boss_reward(text) to authenticated;

-- ============ 2. claim_boss_reward (online): hari WIB ============
-- Sama dengan versi 202611110002; satu-satunya perubahan: awal hari = 00.00 WIB (bukan 00.00 UTC).
create or replace function public.claim_boss_reward(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_coins constant bigint := 500;   -- = Config.DRAGON_REWARD di klien
  c_gems  constant bigint := 10;
  c_daily constant int    := 10;    -- batas hadiah boss online per akun per hari WIB; menahan farming lewat room palsu
  v_uid    uuid := auth.uid();
  v_room   public.game_rooms;
  v_widx   int;
  v_winner text;
  v_n      int;
  v_res    jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id;
  if v_room.status <> 'finished' then return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); end if;
  v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                 then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
  v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
  if v_winner is null then return jsonb_build_object('ok', false, 'reason', 'no_result'); end if;
  if v_winner <> v_uid::text then return jsonb_build_object('ok', false, 'reason', 'not_winner'); end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select count(*) into v_n from public.wallet_ledger
    where user_id = v_uid and reason = 'boss' and created_at >= public._wib_day_start();
  if v_n >= c_daily then return jsonb_build_object('ok', false, 'reason', 'daily_cap'); end if;

  v_res := public._wallet_apply(v_uid, c_coins, c_gems, 'boss', p_room_id::text);
  return v_res || jsonb_build_object('reward_coins', c_coins, 'reward_gems', c_gems);
end;
$$;
revoke all on function public.claim_boss_reward(uuid) from public, anon;
grant execute on function public.claim_boss_reward(uuid) to authenticated;

-- ============ 3. Sisa jatah hari ini (untuk UI) ============
create or replace function public.reward_caps_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_cpu_daily constant int := 5; c_online_daily constant int := 10;
  v_uid uuid := auth.uid(); v_start timestamptz := public._wib_day_start(); v_cpu int; v_on int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select count(*) filter (where reason = 'boss_cpu'), count(*) filter (where reason = 'boss')
    into v_cpu, v_on from public.wallet_ledger
   where user_id = v_uid and reason in ('boss_cpu', 'boss') and created_at >= v_start;
  return jsonb_build_object(
    'boss_cpu_left',    greatest(c_cpu_daily - v_cpu, 0),
    'boss_online_left', greatest(c_online_daily - v_on, 0),
    'tz', 'Asia/Jakarta', 'seconds_to_reset', public._secs_to_wib_reset());
end;
$$;
revoke all on function public.reward_caps_get() from public, anon;
grant execute on function public.reward_caps_get() to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611120001_wallet_b6_ad_reward.sql
-- ---------------------------------------------------------------------------
-- Dompet server, TAHAP B6: emerald dari iklan berhadiah (rewarded ad). Terapkan SETELAH 202611110004_wallet_b4_caps.sql.
--
--   claim_ad_reward(token): +5 emerald per klaim (nominal DI SERVER, klien tidak mengirim jumlah).
--     Idempoten per token (kunci ledger (user, 'ad', token)), maks 5 klaim per hari WIB, jarak minimal 60 detik.
--   ad_reward_get(): sisa jatah hari ini + hitung mundur reset, untuk UI.
--
-- BATAS KEPERCAYAAN: token dibuat oleh klien, jadi server TIDAK tahu iklan benar-benar ditonton. Batas harian dan
-- jarak hanya MEMBATASI kerugian (maks 5 x 5 = 25 emerald/hari/akun). Untuk menutup celah ini sepenuhnya, jaringan iklan
-- harus memanggil balik server (server-side verification, mis. AdMob SSV): server memasukkan token ke tabel "iklan
-- terverifikasi" dan claim_ad_reward hanya menerima token yang ada di sana. Belum dikerjakan; ubah c_* di bawah bila perlu.

create or replace function public.claim_ad_reward(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_gems     constant bigint := 5;    -- emerald per iklan
  c_daily    constant int    := 5;    -- batas klaim per akun per hari WIB
  c_gap_secs constant int    := 60;   -- jarak minimal antar klaim
  v_uid   uuid := auth.uid();
  v_start timestamptz := public._wib_day_start();
  v_n     int;
  v_last  timestamptz;
  v_wait  int;
  v_res   jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{8,64}$' then
    return jsonb_build_object('ok', false, 'reason', 'token-tidak-valid');
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;     -- serialisasi: batas tidak bisa dilompati paralel

  if exists (select 1 from public.wallet_ledger where user_id = v_uid and reason = 'ad' and ref_key = p_token) then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim');
  end if;

  select count(*), max(created_at) into v_n, v_last
    from public.wallet_ledger where user_id = v_uid and reason = 'ad' and created_at >= v_start;
  if v_n >= c_daily then
    return jsonb_build_object('ok', false, 'reason', 'daily_cap', 'cap', c_daily, 'seconds_to_reset', public._secs_to_wib_reset());
  end if;
  if v_last is not null and now() < v_last + make_interval(secs => c_gap_secs) then
    v_wait := ceil(extract(epoch from (v_last + make_interval(secs => c_gap_secs)) - now()))::int;
    return jsonb_build_object('ok', false, 'reason', 'terlalu-cepat', 'tunggu_detik', v_wait);
  end if;

  v_res := public._wallet_apply(v_uid, 0, c_gems, 'ad', p_token);
  return v_res || jsonb_build_object('reward_gems', c_gems, 'sisa_hari_ini', c_daily - v_n - 1,
                                     'seconds_to_reset', public._secs_to_wib_reset());
end;
$$;
revoke all on function public.claim_ad_reward(text) from public, anon;
grant execute on function public.claim_ad_reward(text) to authenticated;

create or replace function public.ad_reward_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_gems constant bigint := 5; c_daily constant int := 5; c_gap_secs constant int := 60;
  v_uid uuid := auth.uid(); v_start timestamptz := public._wib_day_start(); v_n int; v_last timestamptz; v_wait int := 0;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select count(*), max(created_at) into v_n, v_last
    from public.wallet_ledger where user_id = v_uid and reason = 'ad' and created_at >= v_start;
  if v_last is not null and now() < v_last + make_interval(secs => c_gap_secs) then
    v_wait := ceil(extract(epoch from (v_last + make_interval(secs => c_gap_secs)) - now()))::int;
  end if;
  return jsonb_build_object('gems', c_gems, 'cap', c_daily, 'left', greatest(c_daily - v_n, 0), 'tunggu_detik', v_wait,
                            'tz', 'Asia/Jakarta', 'seconds_to_reset', public._secs_to_wib_reset());
end;
$$;
revoke all on function public.ad_reward_get() from public, anon;
grant execute on function public.ad_reward_get() to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611130001_player_outfits.sql
-- ---------------------------------------------------------------------------
-- Outfit pribadi + tampilan aktif di SERVER. Terapkan SETELAH 202611120001_wallet_b6_ad_reward.sql
-- (butuh item_catalog + player_inventory dari B2 dan is_game_room_member dari 202611060001).
--
-- Isi:
--   1. item_catalog.gender : gender tiap item gear ('m' | 'f' | null = semua). Diisi dari katalog klien lewat
--                            tools/wallet/gen-item-seed.js (blok GEAR GENDER SEED di bawah; jangan edit tangan).
--   2. player_outfits      : maksimal 5 slot per pemain (slot 0..4), data tervalidasi SERVER.
--   3. player_appearance   : tampilan aktif (look, equipped, gearDye) supaya ikut ke perangkat lain dan bisa dilihat
--                            pemain lain di room multiplayer.
--
-- Aturan (mengikuti pola wallet B1/B2): tabel RLS aktif + tanpa akses langsung untuk klien; semua lewat RPC
-- security definer yang memakai auth.uid(). Validasi satu pintu di fungsi internal _outfit_normalize /
-- _appearance_normalize; data yang ditolak tidak menulis apa pun (tidak ada simpan setengah).
-- Kepemilikan: item dimiliki bila item starter ATAU ada di player_inventory (starter tidak disimpan di inventory server).
-- Bentuk data outfit sama dengan PlayerData klien (assets/js/player-data.js, cleanOutfitData):
--   { gender:'m'|'f', top|legs|boots|helm|chest|shoulder|cape|weapon:{id, dye?}, accessories:[{id, dye?}] }

-- ============ 1. Gender item ============
alter table public.item_catalog add column if not exists gender text check (gender is null or gender in ('m', 'f'));

-- BEGIN GEAR GENDER SEED (dibuat oleh tools/wallet/gen-item-seed.js; jangan edit tangan)
update public.item_catalog c set gender = v.g
from (values
  ('gear.acc.beard', 'm'),
  ('gear.acc.belt', null),
  ('gear.acc.bow', 'f'),
  ('gear.acc.earrings', 'f'),
  ('gear.acc.glasses', null),
  ('gear.acc.gloves', null),
  ('gear.acc.goggles', null),
  ('gear.acc.mustache', 'm'),
  ('gear.acc.necklace', 'f'),
  ('gear.acc.pack', null),
  ('gear.acc.purse', 'f'),
  ('gear.acc.scarf', null),
  ('gear.boots.cloth', null),
  ('gear.boots.flat', 'f'),
  ('gear.boots.knee', 'f'),
  ('gear.boots.mahkota', null),
  ('gear.boots.mary', 'f'),
  ('gear.boots.none', null),
  ('gear.boots.rajablok', null),
  ('gear.boots.rival', null),
  ('gear.boots.sandal', null),
  ('gear.boots.shoes', null),
  ('gear.boots.shuri', null),
  ('gear.boots.tall', null),
  ('gear.cape.long', null),
  ('gear.cape.mahkota', null),
  ('gear.cape.rajablok', null),
  ('gear.cape.rival', null),
  ('gear.cape.short', null),
  ('gear.cape.shuri', null),
  ('gear.cape.wings', 'f'),
  ('gear.chest.bodice', 'f'),
  ('gear.chest.leather', null),
  ('gear.chest.mahkota', null),
  ('gear.chest.plate', null),
  ('gear.chest.rajablok', null),
  ('gear.chest.rival', null),
  ('gear.chest.shuri', null),
  ('gear.chest.valk', 'f'),
  ('gear.eyes.mahkota', null),
  ('gear.eyes.rajablok', null),
  ('gear.eyes.rival', null),
  ('gear.eyes.shuri', null),
  ('gear.hair.mahkota', null),
  ('gear.hair.rajablok', null),
  ('gear.hair.rival', null),
  ('gear.hair.shuri', null),
  ('gear.helm.beret', 'f'),
  ('gear.helm.crown', null),
  ('gear.helm.flowers', 'f'),
  ('gear.helm.knight', null),
  ('gear.helm.mahkota', null),
  ('gear.helm.rajablok', null),
  ('gear.helm.ribbon', 'f'),
  ('gear.helm.rival', null),
  ('gear.helm.shuri', null),
  ('gear.helm.straw', null),
  ('gear.helm.tiara', 'f'),
  ('gear.helm.wizard', null),
  ('gear.legs.bare', null),
  ('gear.legs.formal', 'm'),
  ('gear.legs.lskirt', 'f'),
  ('gear.legs.mahkota', null),
  ('gear.legs.pants', null),
  ('gear.legs.rajablok', null),
  ('gear.legs.rival', null),
  ('gear.legs.shorts', null),
  ('gear.legs.shuri', null),
  ('gear.legs.skirt', 'f'),
  ('gear.legs.tights', 'f'),
  ('gear.shoulder.gem', 'f'),
  ('gear.shoulder.leather', null),
  ('gear.shoulder.mahkota', null),
  ('gear.shoulder.pad', null),
  ('gear.shoulder.rajablok', null),
  ('gear.shoulder.rival', null),
  ('gear.shoulder.ruffle', 'f'),
  ('gear.shoulder.shuri', null),
  ('gear.shoulder.spiked', 'm'),
  ('gear.top.blouse', 'f'),
  ('gear.top.cardigan', 'f'),
  ('gear.top.coat', 'm'),
  ('gear.top.dress', 'f'),
  ('gear.top.mahkota', null),
  ('gear.top.overall', null),
  ('gear.top.rajablok', null),
  ('gear.top.rival', null),
  ('gear.top.robe', null),
  ('gear.top.shuri', null),
  ('gear.top.sundress', 'f'),
  ('gear.top.tee', null),
  ('gear.top.tunic', null),
  ('gear.top.vest', null),
  ('gear.weapon.axe', 'm'),
  ('gear.weapon.mahkota', null),
  ('gear.weapon.parasol', 'f'),
  ('gear.weapon.rajablok', null),
  ('gear.weapon.rapier', 'f'),
  ('gear.weapon.rival', null),
  ('gear.weapon.shuri', null),
  ('gear.weapon.staff', null),
  ('gear.weapon.sword', null),
  ('gear.weapon.wand', 'f')
) as v(id, g)
where c.id = v.id;
-- END GEAR GENDER SEED

-- ============ 2. Tabel ============
create table if not exists public.player_outfits (
  user_id    uuid not null references auth.users(id) on delete cascade,
  slot       smallint not null check (slot between 0 and 4),
  name       text not null check (char_length(name) between 1 and 16),
  data       jsonb not null check (jsonb_typeof(data) = 'object'),
  updated_at timestamptz not null default now(),
  primary key (user_id, slot)
);
alter table public.player_outfits enable row level security;
revoke all on public.player_outfits from anon, authenticated;

create table if not exists public.player_appearance (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  look       jsonb check (look is null or jsonb_typeof(look) = 'object'),
  equipped   jsonb not null default '{}'::jsonb check (jsonb_typeof(equipped) = 'object'),
  gear_dye   jsonb not null default '{}'::jsonb check (jsonb_typeof(gear_dye) = 'object'),
  updated_at timestamptz not null default now()
);
alter table public.player_appearance enable row level security;
revoke all on public.player_appearance from anon, authenticated;

-- ============ 3. Fungsi internal (TIDAK bisa dipanggil klien) ============
create or replace function public._bad(p_reason text, p_item text default null) returns jsonb
language sql immutable as $$
  select case when p_item is null then jsonb_build_object('ok', false, 'reason', p_reason)
              else jsonb_build_object('ok', false, 'reason', p_reason, 'item', p_item) end;
$$;
revoke all on function public._bad(text, text) from public, anon, authenticated;

create or replace function public._owns_item(p_user uuid, p_item text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.item_catalog c where c.id = p_item and c.starter)
      or exists (select 1 from public.player_inventory i where i.user_id = p_user and i.item_id = p_item);
$$;
revoke all on function public._owns_item(uuid, text) from public, anon, authenticated;

-- Satu bagian outfit: null bila sah, atau {ok:false, reason, item}. 'none' (bagian kosong) sah bila bukan item katalog.
create or replace function public._outfit_item_error(p_user uuid, p_part text, p_id text, p_gender text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_key text := 'gear.' || p_part || '.' || p_id; v_it public.item_catalog;
begin
  select * into v_it from public.item_catalog where id = v_key and kind = 'gear';
  if not found then
    if p_id = 'none' then return null; end if;
    return public._bad('item-tidak-dikenal', v_key);
  end if;
  if v_it.gender is not null and v_it.gender <> p_gender then return public._bad('gender-tidak-cocok', v_key); end if;
  if not public._owns_item(p_user, v_key) then return public._bad('belum-dimiliki', v_key); end if;
  return null;
end;
$$;
revoke all on function public._outfit_item_error(uuid, text, text, text) from public, anon, authenticated;

-- Validasi + normalisasi data outfit. Return {ok:true, data} atau {ok:false, reason, item?}.
create or replace function public._outfit_normalize(p_user uuid, p_data jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c_parts constant text[] := array['top', 'legs', 'boots', 'helm', 'chest', 'shoulder', 'cape', 'weapon'];
  c_id    constant text   := '^[a-z0-9_]{1,24}$';
  v_gender text; v_out jsonb; v_k text; v_p jsonb; v_id text; v_dye text; v_err jsonb;
  v_acc jsonb; v_a jsonb; v_accs jsonb := '[]'::jsonb; v_seen text[] := '{}';
begin
  if jsonb_typeof(p_data) is distinct from 'object' then return public._bad('data-tidak-valid'); end if;
  v_gender := case when jsonb_typeof(p_data -> 'gender') = 'string' then p_data ->> 'gender' end;
  if v_gender is null or v_gender not in ('m', 'f') then return public._bad('data-tidak-valid'); end if;
  v_out := jsonb_build_object('gender', v_gender);

  foreach v_k in array c_parts loop
    v_p := p_data -> v_k;
    if v_p is null or jsonb_typeof(v_p) = 'null' then v_p := '{"id":"none"}'::jsonb; end if;
    if jsonb_typeof(v_p) <> 'object' or jsonb_typeof(v_p -> 'id') is distinct from 'string' then return public._bad('data-tidak-valid'); end if;
    v_id := v_p ->> 'id';
    if v_id !~ c_id then return public._bad('data-tidak-valid'); end if;
    v_dye := null;
    if v_p ? 'dye' and jsonb_typeof(v_p -> 'dye') <> 'null' then
      if jsonb_typeof(v_p -> 'dye') <> 'string' or (v_p ->> 'dye') !~ c_id then return public._bad('data-tidak-valid'); end if;
      v_dye := v_p ->> 'dye';
    end if;
    v_err := public._outfit_item_error(p_user, v_k, v_id, v_gender);
    if v_err is not null then return v_err; end if;
    v_out := v_out || jsonb_build_object(v_k, case when v_dye is null then jsonb_build_object('id', v_id) else jsonb_build_object('id', v_id, 'dye', v_dye) end);
  end loop;

  v_acc := coalesce(nullif(p_data -> 'accessories', 'null'::jsonb), '[]'::jsonb);
  if jsonb_typeof(v_acc) <> 'array' or jsonb_array_length(v_acc) > 12 then return public._bad('data-tidak-valid'); end if;
  for v_a in select * from jsonb_array_elements(v_acc) loop
    if jsonb_typeof(v_a) <> 'object' or jsonb_typeof(v_a -> 'id') is distinct from 'string' or (v_a ->> 'id') !~ c_id then return public._bad('data-tidak-valid'); end if;
    v_id := v_a ->> 'id';
    v_dye := null;
    if v_a ? 'dye' and jsonb_typeof(v_a -> 'dye') <> 'null' then
      if jsonb_typeof(v_a -> 'dye') <> 'string' or (v_a ->> 'dye') !~ c_id then return public._bad('data-tidak-valid'); end if;
      v_dye := v_a ->> 'dye';
    end if;
    if v_id = 'none' or v_id = any (v_seen) then continue; end if;   -- sama dengan klien: 'none' dan duplikat dibuang
    v_err := public._outfit_item_error(p_user, 'acc', v_id, v_gender);
    if v_err is not null then return v_err; end if;
    v_seen := v_seen || v_id;
    v_accs := v_accs || jsonb_build_array(case when v_dye is null then jsonb_build_object('id', v_id) else jsonb_build_object('id', v_id, 'dye', v_dye) end);
  end loop;
  v_out := v_out || jsonb_build_object('accessories', v_accs);
  return jsonb_build_object('ok', true, 'data', v_out);
end;
$$;
revoke all on function public._outfit_normalize(uuid, jsonb) from public, anon, authenticated;

-- Nama outfit: sama dengan klien (kontrol dan < > dibuang, spasi dirapikan, maks 16). Kosong -> null.
create or replace function public._outfit_name(p_name text) returns text
language sql immutable as $$
  select nullif(left(btrim(regexp_replace(regexp_replace(coalesce(p_name, ''), '[[:cntrl:]<>]+', '', 'g'), '\s+', ' ', 'g')), 16), '');
$$;
revoke all on function public._outfit_name(text) from public, anon, authenticated;

-- Slot yang seharusnya dipakai sebuah item equipment (sama dengan item.slot di klien); null = tidak bisa di-equip.
create or replace function public._item_equip_slot(p_id text) returns text
language sql stable security definer set search_path = public as $$
  select case c.kind
    when 'skin' then 'skin' when 'dice' then 'dice' when 'theme' then 'theme' when 'frame' then 'frame'
    when 'gear' then case when split_part(c.id, '.', 2) = 'acc' then 'g.acc.' || split_part(c.id, '.', 3) else 'g.' || split_part(c.id, '.', 2) end
  end
  from public.item_catalog c where c.id = p_id;
$$;
revoke all on function public._item_equip_slot(text) from public, anon, authenticated;

-- Validasi + normalisasi tampilan aktif. Return {ok:true, look, equipped, gear_dye} atau {ok:false, reason, item?}.
create or replace function public._appearance_normalize(p_user uuid, p_look jsonb, p_equipped jsonb, p_dye jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c_id constant text := '^[a-z0-9_]{1,24}$';
  v_look jsonb := null; v_part text; v_o jsonb; v_h numeric := 1; v_b numeric := 1; v_body jsonb;
  v_eq jsonb := '{}'::jsonb; v_gd jsonb := '{}'::jsonb; r record; v_slot text;
begin
  if p_look is not null and jsonb_typeof(p_look) <> 'null' then
    if jsonb_typeof(p_look) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if jsonb_typeof(p_look -> 'gender') is distinct from 'string' or (p_look ->> 'gender') not in ('m', 'f') then return public._bad('data-tidak-valid'); end if;
    if jsonb_typeof(p_look -> 'skin') is distinct from 'string' or (p_look ->> 'skin') !~ '^s[1-5]$' then return public._bad('data-tidak-valid'); end if;
    v_look := jsonb_build_object('gender', p_look ->> 'gender', 'skin', p_look ->> 'skin');
    foreach v_part in array array['eyes', 'hair'] loop
      v_o := p_look -> v_part;
      if jsonb_typeof(v_o) is distinct from 'object' or jsonb_typeof(v_o -> 'id') is distinct from 'string' or jsonb_typeof(v_o -> 'dye') is distinct from 'string'
         or (v_o ->> 'id') !~ c_id or (v_o ->> 'dye') !~ c_id then return public._bad('data-tidak-valid'); end if;
      v_look := v_look || jsonb_build_object(v_part, jsonb_build_object('id', v_o ->> 'id', 'dye', v_o ->> 'dye'));
    end loop;
    v_body := p_look -> 'body';
    if v_body is not null and jsonb_typeof(v_body) = 'object' then
      if jsonb_typeof(v_body -> 'height') = 'number' and (v_body ->> 'height')::numeric > 0 then v_h := (v_body ->> 'height')::numeric; end if;
      if jsonb_typeof(v_body -> 'build')  = 'number' and (v_body ->> 'build')::numeric  > 0 then v_b := (v_body ->> 'build')::numeric; end if;
    end if;
    v_look := v_look || jsonb_build_object('body', jsonb_build_object('height', least(1.1, greatest(0.9, v_h)), 'build', least(1.15, greatest(0.9, v_b))));
  end if;

  if p_equipped is not null and jsonb_typeof(p_equipped) <> 'null' then
    if jsonb_typeof(p_equipped) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if (select count(*) from jsonb_object_keys(p_equipped)) > 60 then return public._bad('data-tidak-valid'); end if;
    for r in select key, value from jsonb_each(p_equipped) loop
      if jsonb_typeof(r.value) <> 'string' then return public._bad('data-tidak-valid'); end if;
      v_slot := public._item_equip_slot(r.value #>> '{}');
      if v_slot is null or v_slot <> r.key then return public._bad('slot-tidak-cocok', r.value #>> '{}'); end if;
      if not public._owns_item(p_user, r.value #>> '{}') then return public._bad('belum-dimiliki', r.value #>> '{}'); end if;
      v_eq := v_eq || jsonb_build_object(r.key, r.value);
    end loop;
  end if;

  if p_dye is not null and jsonb_typeof(p_dye) <> 'null' then
    if jsonb_typeof(p_dye) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if (select count(*) from jsonb_object_keys(p_dye)) > 120 then return public._bad('data-tidak-valid'); end if;
    for r in select key, value from jsonb_each(p_dye) loop
      if jsonb_typeof(r.value) <> 'string' or (r.value #>> '{}') !~ c_id then return public._bad('data-tidak-valid'); end if;
      if not exists (select 1 from public.item_catalog c where c.id = r.key and c.kind = 'gear') then return public._bad('item-tidak-dikenal', left(r.key, 60)); end if;
      if not public._owns_item(p_user, r.key) then return public._bad('belum-dimiliki', r.key); end if;
      v_gd := v_gd || jsonb_build_object(r.key, r.value);
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'look', v_look, 'equipped', v_eq, 'gear_dye', v_gd);
end;
$$;
revoke all on function public._appearance_normalize(uuid, jsonb, jsonb, jsonb) from public, anon, authenticated;

-- ============ 4. RPC outfit ============
create or replace function public.outfit_list() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('slot', slot, 'name', name, 'data', data, 'updated_at', updated_at) order by slot)
                   from public.player_outfits where user_id = v_uid), '[]'::jsonb);
end;
$$;
revoke all on function public.outfit_list() from public, anon;
grant execute on function public.outfit_list() to authenticated;

-- Simpan outfit baru ke slot kosong pertama (maks 5). Semua item harus dimiliki dan cocok gender.
create or replace function public.outfit_save(p_name text, p_data jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_name text := public._outfit_name(p_name); v_n jsonb; v_slot int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_name is null then return public._bad('nama-kosong'); end if;
  perform pg_advisory_xact_lock(hashtextextended('outfit:' || v_uid::text, 0));   -- serialisasi per pemain: tidak ada slot ganda/melebihi batas
  v_n := public._outfit_normalize(v_uid, p_data);
  if not (v_n ->> 'ok')::boolean then return v_n; end if;
  select s into v_slot from generate_series(0, 4) s
    where not exists (select 1 from public.player_outfits o where o.user_id = v_uid and o.slot = s) order by s limit 1;
  if v_slot is null then return public._bad('slot-penuh'); end if;
  insert into public.player_outfits(user_id, slot, name, data) values (v_uid, v_slot, v_name, v_n -> 'data');
  return jsonb_build_object('ok', true, 'slot', v_slot, 'name', v_name, 'data', v_n -> 'data');
end;
$$;
revoke all on function public.outfit_save(text, jsonb) from public, anon;
grant execute on function public.outfit_save(text, jsonb) to authenticated;

create or replace function public.outfit_rename(p_slot int, p_name text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_name text := public._outfit_name(p_name); v_rows int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_name is null then return public._bad('nama-kosong'); end if;
  update public.player_outfits set name = v_name, updated_at = now() where user_id = v_uid and slot = p_slot;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return public._bad('tidak-ada'); end if;
  return jsonb_build_object('ok', true, 'slot', p_slot, 'name', v_name);
end;
$$;
revoke all on function public.outfit_rename(int, text) from public, anon;
grant execute on function public.outfit_rename(int, text) to authenticated;

create or replace function public.outfit_delete(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_rows int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  delete from public.player_outfits where user_id = v_uid and slot = p_slot;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return public._bad('tidak-ada'); end if;
  return jsonb_build_object('ok', true, 'slot', p_slot);
end;
$$;
revoke all on function public.outfit_delete(int) from public, anon;
grant execute on function public.outfit_delete(int) to authenticated;

-- ============ 5. RPC tampilan aktif ============
-- Simpan tampilan aktif milik sendiri. Klien mengirim isi PlayerData (look, equipped, gearDye); server memvalidasi
-- kepemilikan/slot/format dan menulis seluruhnya atau tidak sama sekali.
create or replace function public.appearance_save(p_look jsonb, p_equipped jsonb, p_gear_dye jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_n jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  v_n := public._appearance_normalize(v_uid, p_look, p_equipped, p_gear_dye);
  if not (v_n ->> 'ok')::boolean then return v_n; end if;
  insert into public.player_appearance(user_id, look, equipped, gear_dye, updated_at)
    values (v_uid, nullif(v_n -> 'look', 'null'::jsonb), v_n -> 'equipped', v_n -> 'gear_dye', now())
    on conflict (user_id) do update set look = excluded.look, equipped = excluded.equipped, gear_dye = excluded.gear_dye, updated_at = now();
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.appearance_save(jsonb, jsonb, jsonb) from public, anon;
grant execute on function public.appearance_save(jsonb, jsonb, jsonb) to authenticated;

create or replace function public.appearance_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_a public.player_appearance;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_a from public.player_appearance where user_id = v_uid;
  if not found then return jsonb_build_object('found', false); end if;
  return jsonb_build_object('found', true, 'look', v_a.look, 'equipped', v_a.equipped, 'gear_dye', v_a.gear_dye, 'updated_at', v_a.updated_at);
end;
$$;
revoke all on function public.appearance_get() from public, anon;
grant execute on function public.appearance_get() to authenticated;

-- Tampilan aktif semua anggota sebuah room (hanya untuk anggota room itu). Pemain tanpa data tidak muncul.
create or replace function public.room_appearance_get(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_game_room_member(p_room_id) then raise exception 'NOT_ROOM_MEMBER'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('user_id', a.user_id, 'look', a.look, 'equipped', a.equipped, 'gear_dye', a.gear_dye) order by a.user_id)
    from public.player_appearance a
    where a.user_id in (
      select (e ->> 'id')::uuid from public.game_rooms r, jsonb_array_elements(r.players) e
      where r.id = p_room_id and (e ->> 'id') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.room_appearance_get(uuid) from public, anon;
grant execute on function public.room_appearance_get(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611140001_buy_set.sql
-- ---------------------------------------------------------------------------
-- Beli SET gear atomik (tahap c). Terapkan SETELAH 202611130001_player_outfits.sql
-- (butuh item_catalog, player_inventory, _wallet_apply, _wallet_ensure dari B1/B2).
--
-- buy_set(p_item_ids text[]): server menghitung total dari item_catalog, memotong koin SEKALI, dan memasukkan
-- semua item belum-dimiliki dalam SATU transaksi. Semua berhasil atau semua gagal; klien tidak mengirim harga.
-- Pola mengikuti buy_item: kunci baris dompet, _wallet_apply untuk ledger, alasan penolakan sama.
--
-- Hasil ok  : {ok:true, items:[id baru], skipped:[id sudah dimiliki], spent, coins, gems}
--             semua sudah dimiliki -> ok dengan spent 0 dan items [] (tidak ada ledger).
-- Hasil gagal (tidak menulis apa pun):
--   tidak-tersedia : daftar kosong/null, elemen null, id tak dikenal, bukan gear, item starter, tanpa harga.
--                    SATU item tidak dijual menolak SELURUH set (bukan beli sebagian).
--   terlalu-banyak : > 20 id unik (dihitung setelah id berulang digabung) atau > 200 elemen mentah.
--   saldo-kurang   : total item belum dimiliki > koin, dengan nilai 'kurang'.
-- Urutan pemeriksaan (ditiru persis oleh PlayerData.purchaseSet di klien untuk tamu):
--   kosong/null -> elemen mentah > 200 -> elemen null -> gabung id, unik > 20 -> validitas katalog -> kepemilikan -> saldo.
-- Ledger: satu baris reason 'buy_set', ref_key 'set:' || md5(id baru terurut) -> retry set yang sama tidak menagih dua kali.

create or replace function public.buy_set(p_item_ids text[]) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_max_unique constant int := 20;
  c_max_raw    constant int := 200;
  v_uid    uuid := auth.uid();
  v_ids    text[];
  v_good   int;
  v_new    text[];
  v_skip   text[];
  v_total  bigint;
  v_coins  bigint;
  v_gems   bigint;
  v_res    jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  if p_item_ids is null or cardinality(p_item_ids) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;
  if cardinality(p_item_ids) > c_max_raw then
    return jsonb_build_object('ok', false, 'reason', 'terlalu-banyak');
  end if;
  if exists (select 1 from unnest(p_item_ids) x where x is null) then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  -- id berulang digabung (anti-dobel)
  select array_agg(distinct x order by x) into v_ids from unnest(p_item_ids) x;
  if cardinality(v_ids) > c_max_unique then
    return jsonb_build_object('ok', false, 'reason', 'terlalu-banyak');
  end if;

  -- semua id harus gear yang dijual
  select count(*) into v_good from public.item_catalog
    where id = any(v_ids) and kind = 'gear' and not starter and not stackable and price_coins is not null;
  if v_good <> cardinality(v_ids) then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;   -- kunci dompet DULU, baru baca kepemilikan

  select coalesce(array_agg(id order by id), '{}') into v_skip
    from public.item_catalog c
    where c.id = any(v_ids) and exists (select 1 from public.player_inventory i where i.user_id = v_uid and i.item_id = c.id);
  select coalesce(array_agg(id order by id), '{}') into v_new
    from public.item_catalog c
    where c.id = any(v_ids) and not (c.id = any(v_skip));

  select coins, gems into v_coins, v_gems from public.player_wallet where user_id = v_uid;

  if cardinality(v_new) = 0 then
    return jsonb_build_object('ok', true, 'items', '[]'::jsonb, 'skipped', to_jsonb(v_skip), 'spent', 0,
                              'coins', v_coins, 'gems', v_gems);
  end if;

  select sum(price_coins) into v_total from public.item_catalog where id = any(v_new);
  if v_coins < v_total then
    return jsonb_build_object('ok', false, 'reason', 'saldo-kurang', 'kurang', v_total - v_coins);
  end if;

  v_res := public._wallet_apply(v_uid, -v_total, 0, 'buy_set', 'set:' || md5(array_to_string(v_new, ',')));
  if (v_res ->> 'duplicate')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
  end if;

  insert into public.player_inventory(user_id, item_id)
    select v_uid, unnest(v_new)
    on conflict (user_id, item_id) do nothing;

  return jsonb_build_object('ok', true, 'items', to_jsonb(v_new), 'skipped', to_jsonb(v_skip), 'spent', v_total,
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.buy_set(text[]) from public, anon;
grant execute on function public.buy_set(text[]) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611150001_player_prefs.sql
-- ---------------------------------------------------------------------------
-- Preferensi pemain di server, TAHAP 7b. Terapkan SETELAH 202611140001_buy_set.sql.
--
-- Tujuan: pengaturan (musik, suara, kamera, auto-roll, siang/malam, map & power room, ambience, pengaturan umum)
-- ikut akun ke perangkat lain. Klien (UT.Prefs) tetap menyimpan salinan lokal sebagai cache cepat; server = sumber
-- bersama lintas perangkat.
--
-- Aturan:
--   * Tabel tertutup untuk klien (RLS aktif, semua hak dicabut). Akses HANYA lewat get_my_prefs / set_my_prefs.
--   * set_my_prefs menerima objek JSON, hanya kunci yang ada di daftar putih yang disimpan, ukuran maks 8 KB.
--   * Tidak ada data uang/progres di sini: ini murni preferensi tampilan/perangkat.

create table if not exists public.player_prefs (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  prefs      jsonb not null default '{}'::jsonb
             check (jsonb_typeof(prefs) = 'object' and octet_length(prefs::text) <= 8192),
  updated_at timestamptz not null default now()
);
alter table public.player_prefs enable row level security;
revoke all on public.player_prefs from anon, authenticated;

-- Baca preferensi akun. Return {ok, prefs, updated_at}; akun yang belum pernah menyimpan mendapat prefs = {}.
create or replace function public.get_my_prefs() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_row public.player_prefs;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_row from public.player_prefs where user_id = v_uid;
  return jsonb_build_object('ok', true, 'prefs', coalesce(v_row.prefs, '{}'::jsonb), 'updated_at', v_row.updated_at);
end;
$$;
revoke all on function public.get_my_prefs() from public, anon;
grant execute on function public.get_my_prefs() to authenticated;

-- Simpan (ganti seluruh) preferensi akun. Kunci di luar daftar putih dibuang diam-diam.
create or replace function public.set_my_prefs(p_prefs jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid   uuid := auth.uid();
  c_keys  constant text[] := array['settings','musicVol','musicOn','sfxVol','autoDN','night','autoRoll','cam','roomMap','roomPowers','ambience'];
  v_clean jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_prefs is null or jsonb_typeof(p_prefs) <> 'object' then raise exception 'BAD_PREFS'; end if;
  if octet_length(p_prefs::text) > 8192 then raise exception 'PREFS_TOO_LARGE'; end if;
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) into v_clean
    from jsonb_each(p_prefs) e where e.key = any (c_keys);
  insert into public.player_prefs(user_id, prefs, updated_at) values (v_uid, v_clean, now())
    on conflict (user_id) do update set prefs = excluded.prefs, updated_at = now();
  return jsonb_build_object('ok', true, 'prefs', v_clean);
end;
$$;
revoke all on function public.set_my_prefs(jsonb) from public, anon;
grant execute on function public.set_my_prefs(jsonb) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611160001_frame_catalog.sql
-- ---------------------------------------------------------------------------
-- Frame profil: daftarkan 14 frame (4 lama + 10 baru) ke katalog SERVER.
-- Harga/starter dibaca server dari item_catalog (bukan dari klien/localStorage). Aman diulang (upsert).
-- Sumber kebenaran: assets/js/item-catalog.js -> tools/wallet/gen-item-seed.js (jalankan --check sebelum deploy).
insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('frame.amethyst', 'frame', 1500, false, false),
  ('frame.celestial', 'frame', 7500, false, false),
  ('frame.copper', 'frame', 350, false, false),
  ('frame.cosmic', 'frame', 8000, false, false),
  ('frame.default', 'frame', null, true, false),
  ('frame.diamond', 'frame', 1200, false, false),
  ('frame.dragon', 'frame', 4000, false, false),
  ('frame.ender', 'frame', 2500, false, false),
  ('frame.gold', 'frame', 800, false, false),
  ('frame.iron', 'frame', 500, false, false),
  ('frame.nether', 'frame', 2000, false, false),
  ('frame.phoenix', 'frame', 5500, false, false),
  ('frame.stone', 'frame', 150, false, false),
  ('frame.storm', 'frame', 3000, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;


-- ---------------------------------------------------------------------------
-- >>> 202611170001_dice_catalog.sql
-- ---------------------------------------------------------------------------
-- Dadu: daftarkan 24 skin dadu (koleksi Dragon Roll) ke katalog SERVER.
-- Harga/starter dibaca server dari item_catalog (bukan dari klien/localStorage/hardcode di gameplay). Aman diulang (upsert).
-- Sumber kebenaran: assets/js/item-catalog.js -> tools/wallet/gen-item-seed.js (jalankan --check sebelum deploy).
-- Harga dadu baru adalah usulan berdasarkan rarity/tier; ubah di item-catalog.js lalu jalankan gen-item-seed.js --write dan terapkan ulang.
insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('dice.amethyst', 'dice', 450, false, false),
  ('dice.copper', 'dice', 150, false, false),
  ('dice.diamond', 'dice', 450, false, false),
  ('dice.dragon', 'dice', 3500, false, false),
  ('dice.emas', 'dice', 900, false, false),
  ('dice.emerald', 'dice', 450, false, false),
  ('dice.ender', 'dice', 1800, false, false),
  ('dice.frost', 'dice', 900, false, false),
  ('dice.iron', 'dice', 200, false, false),
  ('dice.klasik', 'dice', null, true, false),
  ('dice.lapis', 'dice', 250, false, false),
  ('dice.magma', 'dice', 900, false, false),
  ('dice.matrix', 'dice', 2200, false, false),
  ('dice.netherite', 'dice', 1800, false, false),
  ('dice.obsidian', 'dice', 500, false, false),
  ('dice.prismarine', 'dice', 900, false, false),
  ('dice.quartz', 'dice', 900, false, false),
  ('dice.redstone', 'dice', 500, false, false),
  ('dice.rumput', 'dice', 100, false, false),
  ('dice.sculk', 'dice', 1800, false, false),
  ('dice.stone', 'dice', 100, false, false),
  ('dice.tnt', 'dice', 200, false, false),
  ('dice.void', 'dice', 1800, false, false),
  ('dice.wood', 'dice', 100, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;


-- ---------------------------------------------------------------------------
-- >>> 202611180001_tambang.sql
-- ---------------------------------------------------------------------------
-- Tambang (penambang emerald pasif), SERVER-SIDE. Terapkan SETELAH 202611170001_dice_catalog.sql
-- (butuh dompet B1-B4: _wallet_apply, _wallet_ensure, _wib_today). Spesifikasi: doc/fitur/tambang/TAMBANG.md.
--
--   3 slot per akun. Slot terkunci sampai dibuka dengan Coin. Tiap slot menghasilkan Emerald per jam ke "peti" (kapasitas terbatas).
--   Produksi dihitung MALAS (lazy) dari jam server: tidak butuh cron. Klien tidak pernah mengirim nominal/waktu.
--   Collect memindahkan bagian BULAT isi peti ke dompet lewat _wallet_apply (ledger idempoten); pecahan tetap di peti.
--   Semua angka ekonomi ada di fungsi _mine_* di bawah (satu-satunya tempat); mine_get() mengirimnya ke klien.

-- ============ 1. Tabel ============
create table if not exists public.player_mines (
  user_id     uuid not null references auth.users(id) on delete cascade,
  slot        smallint not null check (slot between 1 and 3),
  speed_lv    smallint not null default 1 check (speed_lv between 1 and 5),
  cap_lv      smallint not null default 1 check (cap_lv between 1 and 5),
  stock       numeric(12,4) not null default 0 check (stock >= 0),   -- isi peti saat stock_at
  stock_at    timestamptz not null default now(),
  boost_until timestamptz,
  boost_day   date,                                                  -- hari WIB penghitung boost_count
  boost_count smallint not null default 0,
  boost_seq   int not null default 0,                                -- total boost seumur akun (kunci ledger unik)
  collect_seq int not null default 0,                                -- total collect seumur slot (kunci ledger unik)
  created_at  timestamptz not null default now(),
  primary key (user_id, slot)
);
alter table public.player_mines enable row level security;           -- tanpa policy: hanya lewat RPC security definer
revoke all on public.player_mines from public, anon, authenticated;

-- ============ 2. Konfigurasi ekonomi (ubah angka DI SINI) ============
create or replace function public._mine_base_rate(p_slot int) returns numeric
language sql immutable as $$ select (array[0.20, 0.30, 0.50]::numeric[])[p_slot] $$;            -- Emerald/jam Lv1
create or replace function public._mine_unlock_cost(p_slot int) returns bigint
language sql immutable as $$ select (array[500, 2500, 10000]::bigint[])[p_slot] $$;             -- Coin buka slot
create or replace function public._mine_speed_mult(p_lv int) returns numeric
language sql immutable as $$ select (array[1.00, 1.25, 1.50, 1.75, 2.00]::numeric[])[p_lv] $$;
create or replace function public._mine_cap(p_lv int) returns int
language sql immutable as $$ select (array[15, 20, 25, 30, 40]::int[])[p_lv] $$;                -- kapasitas peti (Emerald)
-- Biaya naik KE level p_to (2..5), dikali faktor slot 1.0 / 1.5 / 2.0
create or replace function public._mine_up_cost(p_kind text, p_slot int, p_to int) returns bigint
language sql immutable as $$
  select round(
    case p_kind when 'speed' then (array[0, 400, 1000, 2500, 6000]::numeric[])[p_to]
                when 'cap'   then (array[0, 300,  800, 2000, 5000]::numeric[])[p_to] end
    * (array[1.0, 1.5, 2.0]::numeric[])[p_slot])::bigint
$$;
create or replace function public._mine_boost_cost(p_slot int) returns bigint
language sql immutable as $$ select (array[150, 200, 300]::bigint[])[p_slot] $$;
create or replace function public._mine_boost_mult() returns numeric language sql immutable as $$ select 2::numeric $$;
create or replace function public._mine_boost_secs() returns int     language sql immutable as $$ select 4 * 3600 $$;
create or replace function public._mine_boost_daily() returns int    language sql immutable as $$ select 2 $$;   -- per slot per hari WIB
revoke all on function public._mine_base_rate(int), public._mine_unlock_cost(int), public._mine_speed_mult(int), public._mine_cap(int),
  public._mine_up_cost(text, int, int), public._mine_boost_cost(int), public._mine_boost_mult(), public._mine_boost_secs(),
  public._mine_boost_daily() from public, anon, authenticated;

-- ============ 3. Hitung isi peti SAAT INI (tanpa menulis) ============
-- stock + laju x jam; jam di dalam boost dihitung boost_mult kali; dibatasi kapasitas.
create or replace function public._mine_stock_now(r public.player_mines) returns numeric
language plpgsql stable as $$
declare
  v_rate  numeric := public._mine_base_rate(r.slot) * public._mine_speed_mult(r.speed_lv);
  v_cap   numeric := public._mine_cap(r.cap_lv);
  v_h     numeric := greatest(extract(epoch from (now() - r.stock_at)) / 3600.0, 0);
  v_bh    numeric := 0;
begin
  if r.boost_until is not null and r.boost_until > r.stock_at then
    v_bh := greatest(extract(epoch from (least(r.boost_until, now()) - r.stock_at)) / 3600.0, 0);
  end if;
  return round(least(v_cap, r.stock + v_rate * (v_h + v_bh * (public._mine_boost_mult() - 1))), 4);
end;
$$;
revoke all on function public._mine_stock_now(public.player_mines) from public, anon, authenticated;

-- ============ 4. JSON satu slot untuk klien ============
create or replace function public._mine_slot_json(p_user uuid, p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  r        public.player_mines;
  v_stock  numeric; v_cap numeric; v_rate numeric; v_mult numeric := public._mine_boost_mult();
  v_left   int := 0;            -- sisa detik boost
  v_full   int;                 -- detik sampai peti penuh
  v_gain   numeric; v_used int := 0;
begin
  select * into r from public.player_mines where user_id = p_user and slot = p_slot;
  if not found then
    return jsonb_build_object('slot', p_slot, 'unlocked', false, 'unlock_cost', public._mine_unlock_cost(p_slot),
                              'base_rate', public._mine_base_rate(p_slot));
  end if;
  v_stock := public._mine_stock_now(r);
  v_cap   := public._mine_cap(r.cap_lv);
  v_rate  := public._mine_base_rate(p_slot) * public._mine_speed_mult(r.speed_lv);
  if r.boost_until is not null and r.boost_until > now() then
    v_left := ceil(extract(epoch from (r.boost_until - now())))::int;
  end if;
  if r.boost_day = public._wib_today() then v_used := r.boost_count; end if;

  if v_stock >= v_cap then v_full := 0;
  elsif v_left > 0 then
    v_gain := v_rate * v_mult * v_left / 3600.0;                   -- hasil sampai boost berakhir
    if v_cap - v_stock <= v_gain then v_full := ceil((v_cap - v_stock) / (v_rate * v_mult) * 3600)::int;
    else v_full := v_left + ceil((v_cap - v_stock - v_gain) / v_rate * 3600)::int; end if;
  else v_full := ceil((v_cap - v_stock) / v_rate * 3600)::int;
  end if;

  return jsonb_build_object(
    'slot', p_slot, 'unlocked', true,
    'speed_lv', r.speed_lv, 'cap_lv', r.cap_lv,
    'rate', v_rate, 'rate_now', case when v_left > 0 then v_rate * v_mult else v_rate end,
    'cap', v_cap, 'stock', v_stock, 'collectable', floor(v_stock)::int, 'full_in_secs', v_full,
    'next_speed_cost', case when r.speed_lv < 5 then public._mine_up_cost('speed', p_slot, r.speed_lv + 1) end,
    'next_cap_cost',   case when r.cap_lv   < 5 then public._mine_up_cost('cap',   p_slot, r.cap_lv   + 1) end,
    'boost', jsonb_build_object('active', v_left > 0, 'left_secs', v_left, 'cost', public._mine_boost_cost(p_slot),
                                'left_today', greatest(public._mine_boost_daily() - v_used, 0))
  );
end;
$$;
revoke all on function public._mine_slot_json(uuid, int) from public, anon, authenticated;

-- ============ 5. RPC ============
create or replace function public.mine_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_w public.player_wallet; v_slots jsonb := '[]'::jsonb; i int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  select * into v_w from public.player_wallet where user_id = v_uid;
  for i in 1..3 loop v_slots := v_slots || jsonb_build_array(public._mine_slot_json(v_uid, i)); end loop;
  return jsonb_build_object('ok', true, 'coins', v_w.coins, 'gems', v_w.gems, 'slots', v_slots,
    'config', jsonb_build_object('boost_mult', public._mine_boost_mult(), 'boost_secs', public._mine_boost_secs(),
                                 'boost_daily', public._mine_boost_daily(), 'max_speed_lv', 5, 'max_cap_lv', 5));
end;
$$;
revoke all on function public.mine_get() from public, anon;
grant execute on function public.mine_get() to authenticated;

create or replace function public.mine_unlock(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_cost bigint; v_coins bigint; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_slot is null or p_slot not between 1 and 3 then return jsonb_build_object('ok', false, 'reason', 'slot-tidak-valid'); end if;
  perform public._wallet_ensure(v_uid);
  select coins into v_coins from public.player_wallet where user_id = v_uid for update;   -- serialisasi semua aksi tambang akun ini
  if exists (select 1 from public.player_mines where user_id = v_uid and slot = p_slot) then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dibuka');
  end if;
  v_cost := public._mine_unlock_cost(p_slot);
  if v_coins < v_cost then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang', 'butuh', v_cost, 'coins', v_coins); end if;
  v_res := public._wallet_apply(v_uid, -v_cost, 0, 'mine_unlock', 'slot:' || p_slot);
  insert into public.player_mines(user_id, slot) values (v_uid, p_slot);
  return v_res || jsonb_build_object('slot_data', public._mine_slot_json(v_uid, p_slot));
end;
$$;
revoke all on function public.mine_unlock(int) from public, anon;
grant execute on function public.mine_unlock(int) to authenticated;

create or replace function public.mine_upgrade(p_slot int, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_mines; v_coins bigint; v_lv int; v_cost bigint; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_slot is null or p_slot not between 1 and 3 then return jsonb_build_object('ok', false, 'reason', 'slot-tidak-valid'); end if;
  if p_kind is null or p_kind not in ('speed', 'cap') then return jsonb_build_object('ok', false, 'reason', 'jenis-tidak-valid'); end if;
  perform public._wallet_ensure(v_uid);
  select coins into v_coins from public.player_wallet where user_id = v_uid for update;
  select * into r from public.player_mines where user_id = v_uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  v_lv := case p_kind when 'speed' then r.speed_lv else r.cap_lv end;
  if v_lv >= 5 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
  v_cost := public._mine_up_cost(p_kind, p_slot, v_lv + 1);
  if v_coins < v_cost then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang', 'butuh', v_cost, 'coins', v_coins); end if;
  v_res := public._wallet_apply(v_uid, -v_cost, 0, 'mine_upgrade', 'slot:' || p_slot || ':' || p_kind || ':' || (v_lv + 1));
  -- selesaikan produksi dengan laju LAMA sampai sekarang, baru ganti level
  update public.player_mines set
    stock = public._mine_stock_now(r), stock_at = now(),
    speed_lv = case when p_kind = 'speed' then v_lv + 1 else speed_lv end,
    cap_lv   = case when p_kind = 'cap'   then v_lv + 1 else cap_lv end
  where user_id = v_uid and slot = p_slot;
  return v_res || jsonb_build_object('slot_data', public._mine_slot_json(v_uid, p_slot));
end;
$$;
revoke all on function public.mine_upgrade(int, text) from public, anon;
grant execute on function public.mine_upgrade(int, text) to authenticated;

create or replace function public.mine_boost(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_mines; v_coins bigint; v_cost bigint; v_today date := public._wib_today();
        v_used int; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_slot is null or p_slot not between 1 and 3 then return jsonb_build_object('ok', false, 'reason', 'slot-tidak-valid'); end if;
  perform public._wallet_ensure(v_uid);
  select coins into v_coins from public.player_wallet where user_id = v_uid for update;
  select * into r from public.player_mines where user_id = v_uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  if r.boost_until is not null and r.boost_until > now() then return jsonb_build_object('ok', false, 'reason', 'boost-aktif'); end if;
  v_used := case when r.boost_day = v_today then r.boost_count else 0 end;
  if v_used >= public._mine_boost_daily() then
    return jsonb_build_object('ok', false, 'reason', 'batas-harian', 'seconds_to_reset', public._secs_to_wib_reset());
  end if;
  v_cost := public._mine_boost_cost(p_slot);
  if v_coins < v_cost then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang', 'butuh', v_cost, 'coins', v_coins); end if;
  v_res := public._wallet_apply(v_uid, -v_cost, 0, 'mine_boost', 'slot:' || p_slot || ':b:' || (r.boost_seq + 1));
  update public.player_mines set
    stock = public._mine_stock_now(r), stock_at = now(),
    boost_until = now() + make_interval(secs => public._mine_boost_secs()),
    boost_day = v_today, boost_count = v_used + 1, boost_seq = r.boost_seq + 1
  where user_id = v_uid and slot = p_slot;
  return v_res || jsonb_build_object('slot_data', public._mine_slot_json(v_uid, p_slot));
end;
$$;
revoke all on function public.mine_boost(int) from public, anon;
grant execute on function public.mine_boost(int) to authenticated;

create or replace function public.mine_collect(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_mines; v_stock numeric; v_n bigint; v_seq int; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_slot is null or p_slot not between 1 and 3 then return jsonb_build_object('ok', false, 'reason', 'slot-tidak-valid'); end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select * into r from public.player_mines where user_id = v_uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  v_stock := public._mine_stock_now(r);
  v_n := floor(v_stock);
  if v_n < 1 then return jsonb_build_object('ok', false, 'reason', 'peti-kosong', 'slot_data', public._mine_slot_json(v_uid, p_slot)); end if;
  v_seq := r.collect_seq + 1;
  v_res := public._wallet_apply(v_uid, 0, v_n, 'mine_collect', 'slot:' || p_slot || ':' || v_seq);
  update public.player_mines set stock = v_stock - v_n, stock_at = now(), collect_seq = v_seq
  where user_id = v_uid and slot = p_slot;
  return v_res || jsonb_build_object('collected', v_n, 'slot_data', public._mine_slot_json(v_uid, p_slot));
end;
$$;
revoke all on function public.mine_collect(int) from public, anon;
grant execute on function public.mine_collect(int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611190001_tambang_rebalance.sql
-- ---------------------------------------------------------------------------
-- Tambang: seimbangkan ulang ekonomi (Emerald = alat tukar tertinggi, jadi peti kecil dan upgrade mahal).
-- Aman dijalankan walau 202611180001_tambang.sql sudah diterapkan: hanya mengganti fungsi konfigurasi (create or replace).
-- Data pemain tidak diubah; isi peti dibatasi kapasitas baru saat dibaca (least(...) di _mine_stock_now).

create or replace function public._mine_unlock_cost(p_slot int) returns bigint
language sql immutable as $$ select (array[1500, 7500, 30000]::bigint[])[p_slot] $$;            -- Coin buka slot
create or replace function public._mine_cap(p_lv int) returns int
language sql immutable as $$ select (array[5, 8, 12, 16, 20]::int[])[p_lv] $$;                  -- kapasitas peti (Emerald), Lv1 = 5
-- Biaya naik KE level p_to (2..5), dikali faktor slot 1.0 / 1.5 / 2.0
create or replace function public._mine_up_cost(p_kind text, p_slot int, p_to int) returns bigint
language sql immutable as $$
  select round(
    case p_kind when 'speed' then (array[0, 1200, 3500, 9000, 20000]::numeric[])[p_to]
                when 'cap'   then (array[0, 1000, 3000, 7500, 18000]::numeric[])[p_to] end
    * (array[1.0, 1.5, 2.0]::numeric[])[p_slot])::bigint
$$;
create or replace function public._mine_boost_cost(p_slot int) returns bigint
language sql immutable as $$ select (array[400, 600, 900]::bigint[])[p_slot] $$;


-- ---------------------------------------------------------------------------
-- >>> 202611190002_secure_achievement_counters.sql
-- ---------------------------------------------------------------------------
-- Tahap S1 (doc/SERVER_AUTHORITATIVE_PLAN.md): tutup dua celah hasil audit.
--
-- 1) claim_achievement memercayai p_client_value untuk achievement bersumber 'client' (skin, emerald): siapa pun yang
--    memanggil RPC langsung bisa mengklaim semua bintang. Sekarang nilainya dihitung server:
--      skins   = jumlah item kind 'skin' di player_inventory
--      emerald = gems di player_wallet
--    Definisi 'skin' dan 'emerald' dipindah ke source 'server'. Signature fungsi TIDAK berubah (klien lama tetap jalan).
-- 2) bump_player_counter dipanggil klien tanpa batas (maks 20 per panggilan). Sekarang ada batas harian per jenis
--    (hari WIB). Ini PENGETATAN SEMENTARA; perbaikan tuntas = penghitung naik di dalam RPC server (Tahap S2).

update public.achievement_defs set source = 'server' where id in ('skin', 'emerald');

create or replace function public.claim_achievement(p_id text, p_client_value bigint default null)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid   uuid := auth.uid();
  v_def   public.achievement_defs;
  v_s     public.player_stats;
  v_val   bigint;
  v_stars int;
  v_cl    int;
  v_coins int := 0;
  v_gems  int := 0;
  v_w     jsonb;
  i int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_def from public.achievement_defs where id = p_id;
  if not found then raise exception 'BAD_ACHIEVEMENT'; end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid;

  -- Semua nilai dihitung SERVER. p_client_value tetap ada di signature (klien lama tetap jalan) tapi DIABAIKAN.
  v_val := case v_def.stat
             when 'skins'   then (select count(*) from public.player_inventory i
                                    join public.item_catalog c on c.id = i.item_id
                                   where i.user_id = v_uid and c.kind = 'skin')::bigint
             when 'emerald' then coalesce((select w.gems from public.player_wallet w where w.user_id = v_uid), 0)
             else public.player_stat_value(v_s, v_def.stat)
           end;
  select count(*) into v_stars from unnest(v_def.tiers) t where v_val >= t;

  insert into public.player_achievement_claims(user_id, achievement_id) values (v_uid, p_id)
    on conflict do nothing;
  select claimed into v_cl from public.player_achievement_claims
    where user_id = v_uid and achievement_id = p_id for update;

  if v_cl >= v_stars then
    return jsonb_build_object('ok', false, 'reason', 'nothing_to_claim', 'stars', v_stars, 'claimed', v_cl);
  end if;

  for i in (v_cl + 1)..v_stars loop
    v_coins := v_coins + v_def.reward_coins[i];
    v_gems  := v_gems  + v_def.reward_gems[i];
  end loop;

  update public.player_achievement_claims set claimed = v_stars, updated_at = now()
    where user_id = v_uid and achievement_id = p_id;

  perform public._wallet_ensure(v_uid);
  v_w := public._wallet_apply(v_uid, v_coins, v_gems, 'achievement', p_id || ':' || v_cl || '-' || v_stars);

  return jsonb_build_object('ok', true, 'stars', v_stars, 'claimed', v_stars, 'coins', v_coins, 'gems', v_gems,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.claim_achievement(text, bigint) from public, anon;
grant execute on function public.claim_achievement(text, bigint) to authenticated;

-- ============ bump_player_counter: batas harian ============
create table if not exists public.player_counter_daily (
  user_id uuid not null references auth.users(id) on delete cascade,
  day     date not null,
  kind    text not null,
  total   int  not null default 0 check (total >= 0),
  primary key (user_id, day, kind)
);
alter table public.player_counter_daily enable row level security;
revoke all on public.player_counter_daily from anon, authenticated;

create or replace function public.bump_player_counter(p_kind text, p_amount int default 1)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_cap_chests  constant int := 150;   -- batas per hari WIB
  c_cap_missions constant int := 30;
  c_cap_events  constant int := 10;
  v_uid uuid := auth.uid();
  v_amt int := coalesce(p_amount, 1);
  v_day date := (now() at time zone 'Asia/Jakarta')::date;
  v_cap int;
  v_used int;
  v_val int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_kind not in ('chests', 'missions_done', 'events_joined') then raise exception 'BAD_KIND'; end if;
  if v_amt not between 1 and 20 then raise exception 'BAD_AMOUNT'; end if;
  v_cap := case p_kind when 'chests' then c_cap_chests when 'missions_done' then c_cap_missions else c_cap_events end;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  insert into public.player_counter_daily(user_id, day, kind) values (v_uid, v_day, p_kind) on conflict do nothing;
  select total into v_used from public.player_counter_daily
    where user_id = v_uid and day = v_day and kind = p_kind for update;   -- serialisasi: batas tidak bisa dilompati paralel

  v_amt := least(v_amt, v_cap - v_used);
  if v_amt <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'daily_cap', 'kind', p_kind, 'cap', v_cap);
  end if;

  update public.player_counter_daily set total = total + v_amt where user_id = v_uid and day = v_day and kind = p_kind;
  update public.player_stats set
    chests        = chests        + case when p_kind = 'chests'        then v_amt else 0 end,
    missions_done = missions_done + case when p_kind = 'missions_done' then v_amt else 0 end,
    events_joined = events_joined + case when p_kind = 'events_joined' then v_amt else 0 end,
    updated_at    = now()
  where user_id = v_uid;

  select case p_kind when 'chests' then chests when 'missions_done' then missions_done else events_joined end
    into v_val from public.player_stats where user_id = v_uid;
  return jsonb_build_object('ok', true, 'kind', p_kind, 'value', v_val, 'added', v_amt);
end;
$$;
revoke all on function public.bump_player_counter(text, int) from public, anon;
grant execute on function public.bump_player_counter(text, int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611190003_cpu_reward_small_online_room_verified.sql
-- ---------------------------------------------------------------------------
-- Tahap S5 + S6 (doc/SERVER_AUTHORITATIVE_PLAN.md).
--
-- S5 (celah C): lawan CPU tetap memberi XP dan koin, tapi KECIL dan ketat:
--   * XP match CPU: menang +30, kalah +10 (online terverifikasi tetap +120 / +40).
--   * Hadiah boss CPU: 100 koin, 0 gem, maksimal 3 per hari WIB, jeda 3 menit (sebelumnya 500 koin + 10 gem, 5/hari).
--   * Jeda match 45 detik tetap berlaku.
-- S6 (celah D): hadiah/XP/poin online hanya untuk room yang TERVERIFIKASI oleh log server (game_events):
--   * event 'roll' hanya bisa dibuat server (roll_game_dice), jadi tidak bisa dipalsukan klien;
--   * minimal 16 event roll, minimal 2 pemain (akun) berbeda punya event di room itu, dan rentang waktu event
--     minimal 90 detik. Room buatan satu akun tanpa permainan nyata tidak lolos.
--   * Room tak terverifikasi: claim_boss_reward menolak ('room_not_verified'); submit_match_result memperlakukannya
--     seperti lawan CPU (XP kecil, tanpa poin leaderboard).
-- Batasan: dua akun milik orang yang sama yang bermain sungguhan masih lolos; dibatasi 10 hadiah boss per hari.
-- Catatan klien: nominal hadiah di UI dibaca dari balasan server (reward_coins / reward_gems), tidak perlu diubah.

create or replace function public._room_is_verified(p_room_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select
    (select count(*) from public.game_events where room_id = p_room_id and type = 'roll') >= 16
    and (select count(distinct player_id) from public.game_events where room_id = p_room_id) >= 2
    and (select max(created_at) - min(created_at) from public.game_events where room_id = p_room_id) >= interval '90 seconds';
$$;
revoke all on function public._room_is_verified(uuid) from public, anon, authenticated;

create or replace function public.claim_cpu_boss_reward(p_token text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_coins    constant bigint := 100;   -- hadiah CPU kecil (online tetap 500)
  c_gems     constant bigint := 0;     -- CPU: koin saja, tanpa gem
  c_daily    constant int    := 3;     -- batas klaim per akun per hari WIB
  c_gap_secs constant int    := 180;   -- jarak minimal antar klaim
  v_uid   uuid := auth.uid();
  v_start timestamptz := public._wib_day_start();
  v_n     int;
  v_last  timestamptz;
  v_wait  int;
  v_res   jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{8,64}$' then
    return jsonb_build_object('ok', false, 'reason', 'token-tidak-valid');
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;      -- serialisasi: cap tidak bisa dilompati paralel

  -- Token yang sama = klaim yang sama (cek lebih dulu agar kirim ulang tidak dikira "terlalu cepat").
  if exists (select 1 from public.wallet_ledger where user_id = v_uid and reason = 'boss_cpu' and ref_key = p_token) then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim');
  end if;

  select count(*), max(created_at) into v_n, v_last
    from public.wallet_ledger where user_id = v_uid and reason = 'boss_cpu' and created_at >= v_start;
  if v_n >= c_daily then
    return jsonb_build_object('ok', false, 'reason', 'daily_cap', 'cap', c_daily, 'seconds_to_reset', public._secs_to_wib_reset());
  end if;
  if v_last is not null and now() < v_last + make_interval(secs => c_gap_secs) then
    v_wait := ceil(extract(epoch from (v_last + make_interval(secs => c_gap_secs)) - now()))::int;
    return jsonb_build_object('ok', false, 'reason', 'terlalu-cepat', 'tunggu_detik', v_wait);
  end if;

  v_res := public._wallet_apply(v_uid, c_coins, c_gems, 'boss_cpu', p_token);
  return v_res || jsonb_build_object('reward_coins', c_coins, 'reward_gems', c_gems, 'sisa_hari_ini', c_daily - v_n - 1);
end;
$$;
revoke all on function public.claim_cpu_boss_reward(text) from public, anon;
grant execute on function public.claim_cpu_boss_reward(text) to authenticated;

create or replace function public.reward_caps_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_cpu_daily constant int := 3; c_online_daily constant int := 10;
  v_uid uuid := auth.uid(); v_start timestamptz := public._wib_day_start(); v_cpu int; v_on int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select count(*) filter (where reason = 'boss_cpu'), count(*) filter (where reason = 'boss')
    into v_cpu, v_on from public.wallet_ledger
   where user_id = v_uid and reason in ('boss_cpu', 'boss') and created_at >= v_start;
  return jsonb_build_object(
    'boss_cpu_left',    greatest(c_cpu_daily - v_cpu, 0),
    'boss_online_left', greatest(c_online_daily - v_on, 0),
    'tz', 'Asia/Jakarta', 'seconds_to_reset', public._secs_to_wib_reset());
end;
$$;
revoke all on function public.reward_caps_get() from public, anon;
grant execute on function public.reward_caps_get() to authenticated;

create or replace function public.claim_boss_reward(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_coins constant bigint := 500;   -- = Config.DRAGON_REWARD di klien
  c_gems  constant bigint := 10;
  c_daily constant int    := 10;    -- batas hadiah boss online per akun per hari WIB; menahan farming lewat room palsu
  v_uid    uuid := auth.uid();
  v_room   public.game_rooms;
  v_widx   int;
  v_winner text;
  v_n      int;
  v_res    jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id;
  if v_room.status <> 'finished' then return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); end if;
  if not public._room_is_verified(p_room_id) then return jsonb_build_object('ok', false, 'reason', 'room_not_verified'); end if;   -- room palsu/tanpa permainan nyata tidak dapat hadiah
  v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                 then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
  v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
  if v_winner is null then return jsonb_build_object('ok', false, 'reason', 'no_result'); end if;
  if v_winner <> v_uid::text then return jsonb_build_object('ok', false, 'reason', 'not_winner'); end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select count(*) into v_n from public.wallet_ledger
    where user_id = v_uid and reason = 'boss' and created_at >= public._wib_day_start();
  if v_n >= c_daily then return jsonb_build_object('ok', false, 'reason', 'daily_cap'); end if;

  v_res := public._wallet_apply(v_uid, c_coins, c_gems, 'boss', p_room_id::text);
  return v_res || jsonb_build_object('reward_coins', c_coins, 'reward_gems', c_gems);
end;
$$;
revoke all on function public.claim_boss_reward(uuid) from public, anon;
grant execute on function public.claim_boss_reward(uuid) to authenticated;

create or replace function public.submit_match_result(
  p_match_id text,
  p_won boolean,
  p_name text,
  p_xp_total bigint default 0,
  p_room_id uuid default null,
  p_mode text default null,
  p_players int default null,
  p_stats jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  c_xp_win  constant int := 120;   -- match online terverifikasi
  c_xp_loss constant int := 40;
  c_xp_win_cpu  constant int := 30;   -- lawan CPU / room tak terverifikasi: XP kecil
  c_xp_loss_cpu constant int := 10;
  c_pts_win constant int := 100;
  c_pts_loss constant int := 10;
  v_uid    uuid := auth.uid();
  v_name   text := left(btrim(coalesce(p_name, '')), 24);
  v_wk     date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_rows   integer;
  v_s      public.player_stats;
  v_room   public.game_rooms;
  v_online boolean := false;
  v_won    boolean := coalesce(p_won, false);
  v_key    text := p_match_id;
  v_widx   int;
  v_winner text;
  v_pts    int;
  v_gain   int;
  v_xp     bigint;
  v_dice  int := public._clamp_json_int(p_stats, 'dice', 300);
  v_lad   int := public._clamp_json_int(p_stats, 'ladders', 60);
  v_snk   int := public._clamp_json_int(p_stats, 'snakes', 60);
  v_skl   int := public._clamp_json_int(p_stats, 'skills', 100);
  v_drg   int := public._clamp_json_int(p_stats, 'dragon_hits', 100);
  v_ids   text[] := '{}';
  v_swins text[];
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_match_id is null or char_length(p_match_id) not between 1 and 80 then raise exception 'BAD_MATCH_ID'; end if;
  if v_name = '' then v_name := 'Player'; end if;

  if p_room_id is not null then
    if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
    select * into v_room from public.game_rooms where id = p_room_id;
    if v_room.status <> 'finished' then
      return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); -- klien boleh mencoba lagi sebentar lagi
    end if;
    v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                   then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
    v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
    if v_winner is null then
      return jsonb_build_object('ok', false, 'reason', 'no_result');
    end if;
    if public._room_is_verified(p_room_id) then
      v_online := true;
      v_won := (v_winner = v_uid::text);   -- klaim klien (p_won) diabaikan
    end if;                                 -- room tak terverifikasi: diperlakukan seperti lawan CPU (XP kecil, tanpa poin leaderboard)
  end if;

  v_gain := case when v_online then (case when v_won then c_xp_win else c_xp_loss end)
                 else (case when v_won then c_xp_win_cpu else c_xp_loss_cpu end) end;
  v_pts  := case when not v_online then 0 when v_won then c_pts_win else c_pts_loss end;

  insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  if v_s.last_match_at is not null and v_s.last_match_at > now() - interval '45 seconds' then
    return jsonb_build_object('ok', true, 'ignored', 'too_fast');
  end if;

  if v_online then
    perform 1 from public.player_room_credits
      where user_id = v_uid and room_id = p_room_id and credited_at > now() - interval '3 minutes';
    if found then return jsonb_build_object('ok', true, 'duplicate', true); end if;
    insert into public.player_room_credits(user_id, room_id, credited_at) values (v_uid, p_room_id, now())
      on conflict (user_id, room_id) do update set credited_at = excluded.credited_at;
    v_key := left('room:' || p_room_id::text || ':' || to_char(now() at time zone 'utc', 'YYYYMMDDHH24MISS'), 80);
  end if;

  insert into public.player_match_results(user_id, match_id) values (v_uid, v_key) on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

  if v_s.week_key <> v_wk then v_s.week_key := v_wk; v_s.week_points := 0; end if;
  v_xp := least(v_s.xp + v_gain, 1000000);   -- XP dari server, bukan dari klien

  v_swins := v_s.skill_wins;
  if v_won and p_stats is not null and jsonb_typeof(p_stats -> 'skill_ids') = 'array' then
    select coalesce(array_agg(left(x, 30)), '{}') into v_ids
    from (select jsonb_array_elements_text(p_stats -> 'skill_ids') as x limit 8) q
    where btrim(x) <> '';
    select coalesce(array_agg(x order by x), '{}') into v_swins
    from (select distinct x from unnest(v_s.skill_wins || v_ids) as x limit 40) q;
  end if;

  update public.player_stats set
    name          = v_name,
    xp            = v_xp,
    level         = public.level_from_xp(v_xp),
    plays         = v_s.plays + 1,
    wins          = v_s.wins + (case when v_won then 1 else 0 end),
    streak        = case when v_won then v_s.streak + 1 else 0 end,
    best_streak   = greatest(v_s.best_streak, case when v_won then v_s.streak + 1 else 0 end),
    points        = v_s.points + v_pts,
    week_key      = v_s.week_key,
    week_points   = v_s.week_points + v_pts,
    dice_rolls    = v_s.dice_rolls + v_dice,
    ladders       = v_s.ladders + v_lad,
    snakes        = v_s.snakes + v_snk,
    skills_used   = v_s.skills_used + v_skl,
    dragon_hits   = v_s.dragon_hits + v_drg,
    skill_wins    = v_swins,
    last_match_at = now(),
    updated_at    = now()
  where user_id = v_uid;

  insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
  values (v_uid, v_key, v_won, case when v_online then 'online' else 'cpu' end,
          case when p_players between 1 and 8 then p_players end,
          (v_xp - v_s.xp)::int, v_pts,
          jsonb_build_object('dice', v_dice, 'ladders', v_lad, 'snakes', v_snk, 'skills', v_skl, 'dragon_hits', v_drg))
  on conflict do nothing;

  delete from public.player_match_history h
  where h.user_id = v_uid
    and h.id not in (select id from public.player_match_history
                     where user_id = v_uid order by created_at desc, id desc limit 50);

  return jsonb_build_object('ok', true, 'duplicate', false, 'won', v_won, 'online', v_online,
                            'points', v_pts, 'xp_gain', (v_xp - v_s.xp)::int);
end;
$$;
revoke all on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) from public, anon;
grant execute on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611190004_server_derived_counters.sql
-- ---------------------------------------------------------------------------
-- Tahap S2 (doc/SERVER_AUTHORITATIVE_PLAN.md): penghitung naik di dalam aksi server.
--
--   * missions_done: naik di dalam quest_claim / quest_claim_all (server), bukan lagi dikirim klien.
--   * events_joined: tidak punya pemanggil di klien; jenis ini dihapus dari bump_player_counter.
--   * chests: peti dibuka di dalam game yang berjalan di browser (tidak ada aksi server yang bisa dijadikan sumber),
--     jadi jenis ini TETAP dilaporkan klien lewat bump_player_counter, dengan batas harian ketat (150/hari WIB).
--     Penutupan tuntas menunggu verifikasi game di server (opsi simulasi, lihat S5 di dokumen).
-- Klien lama yang masih memanggil bump_player_counter('missions_done'|'events_joined') akan mendapat BAD_KIND dan
-- mengabaikannya (pemanggilnya sudah dibungkus catch).

create or replace function public.quest_claim(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_q public.player_quest; v_reward bigint; v_ready boolean; v_w jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_id not in ('login', 'play', 'win') then raise exception 'BAD_QUEST_ID'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);

  if p_id = any(v_q.claimed) then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  v_ready := case p_id when 'login' then v_q.prog_login >= 1 when 'play' then v_q.prog_play >= 1 else v_q.prog_win >= 3 end;
  if not v_ready then return jsonb_build_object('ok', false, 'reason', 'belum-selesai'); end if;
  v_reward := case p_id when 'login' then 50 when 'play' then 75 else 150 end;

  v_w := public._wallet_apply(v_uid, v_reward, 0, 'quest', v_q.day::text || ':' || p_id);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  update public.player_quest set claimed = array_append(claimed, p_id), updated_at = now() where user_id = v_uid;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats set missions_done = missions_done + 1, updated_at = now() where user_id = v_uid;   -- dihitung server, bukan klien
  return jsonb_build_object('ok', true, 'id', p_id, 'coins', v_reward,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.quest_claim(text) from public, anon;
grant execute on function public.quest_claim(text) to authenticated;

create or replace function public.quest_claim_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_q public.player_quest; v_id text; v_reward bigint; v_sum bigint := 0; v_n int := 0;
  v_w jsonb; v_ready boolean;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);

  foreach v_id in array array['login', 'play', 'win'] loop
    continue when v_id = any(v_q.claimed);
    v_ready := case v_id when 'login' then v_q.prog_login >= 1 when 'play' then v_q.prog_play >= 1 else v_q.prog_win >= 3 end;
    continue when not v_ready;
    v_reward := case v_id when 'login' then 50 when 'play' then 75 else 150 end;
    v_w := public._wallet_apply(v_uid, v_reward, 0, 'quest', v_q.day::text || ':' || v_id);
    if not (v_w ->> 'duplicate')::boolean then
      v_sum := v_sum + v_reward; v_n := v_n + 1;
      update public.player_quest set claimed = array_append(claimed, v_id), updated_at = now() where user_id = v_uid;
    end if;
  end loop;

  if v_n = 0 then return jsonb_build_object('ok', false, 'reason', 'tidak-ada-yang-siap'); end if;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats set missions_done = missions_done + v_n, updated_at = now() where user_id = v_uid;   -- dihitung server, bukan klien
  return jsonb_build_object('ok', true, 'count', v_n, 'coins', v_sum,
                            'wallet_coins', (select coins from public.player_wallet where user_id = v_uid),
                            'wallet_gems',  (select gems  from public.player_wallet where user_id = v_uid));
end;
$$;
revoke all on function public.quest_claim_all() from public, anon;
grant execute on function public.quest_claim_all() to authenticated;

-- ============ bump_player_counter: hanya 'chests' ============
create or replace function public.bump_player_counter(p_kind text, p_amount int default 1)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_cap_chests constant int := 150;   -- batas per hari WIB
  v_uid uuid := auth.uid();
  v_amt int := coalesce(p_amount, 1);
  v_day date := (now() at time zone 'Asia/Jakarta')::date;
  v_used int;
  v_val int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_kind <> 'chests' then raise exception 'BAD_KIND'; end if;
  if v_amt not between 1 and 20 then raise exception 'BAD_AMOUNT'; end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  insert into public.player_counter_daily(user_id, day, kind) values (v_uid, v_day, p_kind) on conflict do nothing;
  select total into v_used from public.player_counter_daily
    where user_id = v_uid and day = v_day and kind = p_kind for update;

  v_amt := least(v_amt, c_cap_chests - v_used);
  if v_amt <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'daily_cap', 'kind', p_kind, 'cap', c_cap_chests);
  end if;

  update public.player_counter_daily set total = total + v_amt where user_id = v_uid and day = v_day and kind = p_kind;
  update public.player_stats set chests = chests + v_amt, updated_at = now() where user_id = v_uid;
  select chests into v_val from public.player_stats where user_id = v_uid;
  return jsonb_build_object('ok', true, 'kind', p_kind, 'value', v_val, 'added', v_amt);
end;
$$;
revoke all on function public.bump_player_counter(text, int) from public, anon;
grant execute on function public.bump_player_counter(text, int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611200001_aura_catalog.sql
-- ---------------------------------------------------------------------------
-- Aura karakter (kategori Efek): daftarkan 15 aura ke katalog SERVER + izinkan slot 'aura' pada tampilan aktif.
-- Terapkan SETELAH 202611130001_player_outfits.sql (butuh _item_equip_slot) dan 202611170001_dice_catalog.sql. Aman diulang.
-- Harga/starter dibaca server dari item_catalog (bukan dari klien/localStorage). Beli lewat buy_item (dompet server), pilihan aura
-- aktif tersimpan di player_appearance.equipped['aura'] dan ikut ke perangkat lain / dilihat pemain di room (room_appearance_get).
-- Sumber kebenaran: assets/js/item-catalog.js -> tools/wallet/gen-item-seed.js (jalankan --check sebelum deploy).
insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('aura.amethyst', 'aura', 1800, false, false),
  ('aura.celestial', 'aura', 10000, false, false),
  ('aura.dragon', 'aura', 6500, false, false),
  ('aura.electric', 'aura', 1000, false, false),
  ('aura.emerald', 'aura', 1000, false, false),
  ('aura.ender', 'aura', 1800, false, false),
  ('aura.flame', 'aura', 600, false, false),
  ('aura.frost', 'aura', 600, false, false),
  ('aura.nature', 'aura', 300, false, false),
  ('aura.nether', 'aura', 1800, false, false),
  ('aura.ocean', 'aura', 1800, false, false),
  ('aura.shadow', 'aura', 3500, false, false),
  ('aura.sculk', 'aura', 3500, false, false),
  ('aura.solar', 'aura', 3500, false, false),
  ('aura.stone', 'aura', 300, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;

-- Slot equip per item: tambah kind 'aura' -> slot 'aura' (satu aura aktif, boleh kosong).
create or replace function public._item_equip_slot(p_id text) returns text
language sql stable security definer set search_path = public as $$
  select case c.kind
    when 'skin' then 'skin' when 'dice' then 'dice' when 'theme' then 'theme' when 'frame' then 'frame' when 'aura' then 'aura'
    when 'gear' then case when split_part(c.id, '.', 2) = 'acc' then 'g.acc.' || split_part(c.id, '.', 3) else 'g.' || split_part(c.id, '.', 2) end
  end
  from public.item_catalog c where c.id = p_id;
$$;
revoke all on function public._item_equip_slot(text) from public, anon, authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611210001_power_catalog_batch2.sql
-- ---------------------------------------------------------------------------
-- Power Batch 2-3: daftarkan 10 Power baru ke katalog SERVER (kind 'powerup', consumable ber-quantity, belum dijual: harga null).
-- Terapkan SETELAH 202611110002_wallet_b2_server.sql. Aman diulang (upsert). Power lama (sword, feather, tnt, totem, grass, potion_odd, potion_even)
-- tidak berubah: id dan stok pemain tetap. Aturan main Power ada di klien (gameplay/config.js C.PUR + usePU); server hanya memegang kepemilikan/jumlah.
-- Sumber kebenaran: assets/js/item-catalog.js -> tools/wallet/gen-item-seed.js (jalankan --check sebelum deploy).
insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('blaze_core', 'powerup', null, false, true),
  ('diamond_sword', 'powerup', null, false, true),
  ('dragon_crystal', 'powerup', null, false, true),
  ('fire_charge', 'powerup', null, false, true),
  ('golden_apple', 'powerup', null, false, true),
  ('ice_crystal', 'powerup', null, false, true),
  ('nether_star', 'powerup', null, false, true),
  ('netherite_sword', 'powerup', null, false, true),
  ('trident', 'powerup', null, false, true),
  ('wooden_shield', 'powerup', null, false, true)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;


-- ---------------------------------------------------------------------------
-- >>> 202611220001_appearance_many.sql
-- ---------------------------------------------------------------------------
-- Tampilan aktif pemain lain untuk halaman Teman & Leaderboard (kosmetik saja: look, equipped, gear_dye).
-- Boleh dibaca: dirimu sendiri, temanmu, pengirim permintaan teman kepadamu, dan pemain yang tampil di leaderboard
-- (player_stats.plays > 0). Maks 50 id per panggilan. Tabel player_appearance tetap tertutup (RLS, tanpa grant).
create or replace function public.appearance_get_many(p_user_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('user_id', a.user_id, 'look', a.look, 'equipped', a.equipped, 'gear_dye', a.gear_dye) order by a.user_id)
    from public.player_appearance a
    where a.user_id = any ((coalesce(p_user_ids, '{}'::uuid[]))[1:50])
      and (a.user_id = v_uid
           or exists (select 1 from public.friendships f where f.user_id = v_uid and f.friend_id = a.user_id)
           or exists (select 1 from public.friend_requests r where r.to_id = v_uid and r.from_id = a.user_id)
           or exists (select 1 from public.player_stats s where s.user_id = a.user_id and s.plays > 0))
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.appearance_get_many(uuid[]) from public, anon;
grant execute on function public.appearance_get_many(uuid[]) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611230001_powerup_stock.sql
-- ---------------------------------------------------------------------------
-- Power-up berstok (consumable). Aturan:
--   * Stok = player_inventory.qty milik tiap akun. Power tidak otomatis dimiliki; dibeli per JUMLAH (buy_powerup).
--   * Memilih Loadout di Room TIDAK mengurangi stok. Stok baru berkurang saat Power benar-benar dipakai (use_powerup).
--   * Yang tidak terpakai tidak pernah dipotong, jadi otomatis "kembali" ke Inventory setelah pertandingan.
--   * Skin, Dice, karakter, dll tetap permanen: hanya kind 'powerup' memakai sistem ini.
-- Harga di bawah HARUS sama dengan assets/js/item-catalog.js (klien hanya menampilkan; server yang menagih).
-- Catatan: buy_item lama memakai kunci ledger item#(qty+1); begitu stok bisa berkurang kunci itu bisa bentrok,
-- jadi power-up dibeli lewat buy_powerup dengan ID operasi unik (p_op_id; kirim ulang ID sama tidak menagih dua kali).

update public.item_catalog c set price_coins = v.p
from (values ('feather', 80), ('tnt', 150), ('totem', 200), ('potion_odd', 60), ('potion_even', 60), ('grass', 100),
             ('sword', 120), ('diamond_sword', 250), ('netherite_sword', 450), ('wooden_shield', 90), ('golden_apple', 200),
             ('fire_charge', 120), ('ice_crystal', 250), ('blaze_core', 400), ('trident', 600), ('dragon_crystal', 800),
             ('nether_star', 1000)) as v(id, p)
where c.id = v.id and c.kind = 'powerup';

create table if not exists public.player_powerup_use (
  user_id uuid not null references auth.users(id) on delete cascade,
  use_id  text not null check (length(use_id) between 8 and 80),
  item_id text not null references public.item_catalog(id),
  used_at timestamptz not null default now(),
  primary key (user_id, use_id)
);
create index if not exists player_powerup_use_recent on public.player_powerup_use(user_id, used_at);
alter table public.player_powerup_use enable row level security;
revoke all on public.player_powerup_use from anon, authenticated;

-- Beli N unit power-up (1..99). Stok maksimum 999 per jenis.
create or replace function public.buy_powerup(p_item_id text, p_qty int, p_op_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid  uuid := auth.uid();
  v_it   public.item_catalog;
  v_res  jsonb;
  v_have int;
  v_cost bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_qty is null or p_qty < 1 or p_qty > 99 then
    return jsonb_build_object('ok', false, 'reason', 'jumlah-tidak-valid');
  end if;
  if p_op_id is null or length(p_op_id) < 8 or length(p_op_id) > 60 then
    return jsonb_build_object('ok', false, 'reason', 'op-id-tidak-valid');
  end if;
  select * into v_it from public.item_catalog where id = p_item_id;
  if not found or v_it.kind <> 'powerup' or v_it.price_coins is null then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;   -- serialisasi beli/pakai/tukar

  select qty into v_have from public.player_inventory where user_id = v_uid and item_id = p_item_id;
  if coalesce(v_have, 0) + p_qty > 999 then
    return jsonb_build_object('ok', false, 'reason', 'stok-penuh', 'qty', coalesce(v_have, 0));
  end if;

  v_cost := v_it.price_coins::bigint * p_qty;
  begin
    v_res := public._wallet_apply(v_uid, -v_cost, 0, 'buy_power', p_item_id || '#' || p_op_id);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then
      return jsonb_build_object('ok', false, 'reason', 'saldo-kurang',
        'kurang', v_cost - (select coins from public.player_wallet where user_id = v_uid));
    end if;
    raise;
  end;
  if (v_res ->> 'duplicate')::boolean then   -- op_id sama dikirim ulang: sudah diproses, jangan tambah stok lagi
    return jsonb_build_object('ok', true, 'duplicate', true, 'item', p_item_id, 'qty', coalesce(v_have, 0),
                              'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
  end if;

  insert into public.player_inventory(user_id, item_id, qty) values (v_uid, p_item_id, p_qty)
    on conflict (user_id, item_id) do update set qty = public.player_inventory.qty + p_qty;
  return jsonb_build_object('ok', true, 'item', p_item_id, 'bought', p_qty, 'spent', v_cost,
                            'qty', coalesce(v_have, 0) + p_qty,
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.buy_powerup(text, int, text) from public, anon;
grant execute on function public.buy_powerup(text, int, text) to authenticated;

-- Pakai 1 unit: stok akun pemanggil -1. use_id unik per pemakaian; kirim ulang use_id sama tidak memotong lagi.
create or replace function public.use_powerup(p_item_id text, p_use_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid  uuid := auth.uid();
  v_it   public.item_catalog;
  v_qty  int;
  v_used public.player_powerup_use;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_use_id is null or length(p_use_id) < 8 or length(p_use_id) > 80 then
    return jsonb_build_object('ok', false, 'reason', 'use-id-tidak-valid');
  end if;
  select * into v_it from public.item_catalog where id = p_item_id;
  if not found or v_it.kind <> 'powerup' then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  -- kunci baris stok: dua pemakaian bersamaan untuk item yang sama diproses bergantian
  select qty into v_qty from public.player_inventory where user_id = v_uid and item_id = p_item_id for update;

  select * into v_used from public.player_powerup_use where user_id = v_uid and use_id = p_use_id;
  if found then
    if v_used.item_id <> p_item_id then
      return jsonb_build_object('ok', false, 'reason', 'use-id-dipakai');
    end if;
    return jsonb_build_object('ok', true, 'duplicate', true, 'item', p_item_id, 'qty', coalesce(v_qty, 0));
  end if;

  if v_qty is null then
    return jsonb_build_object('ok', false, 'reason', 'stok-habis', 'qty', 0);
  end if;

  if v_qty <= 1 then
    delete from public.player_inventory where user_id = v_uid and item_id = p_item_id;   -- qty >= 1 (constraint): stok 0 = baris dihapus
    v_qty := 0;
  else
    update public.player_inventory set qty = qty - 1 where user_id = v_uid and item_id = p_item_id;
    v_qty := v_qty - 1;
  end if;
  insert into public.player_powerup_use(user_id, use_id, item_id) values (v_uid, p_use_id, p_item_id);
  delete from public.player_powerup_use where user_id = v_uid and used_at < now() - interval '3 days';
  return jsonb_build_object('ok', true, 'item', p_item_id, 'qty', v_qty);
end;
$$;
revoke all on function public.use_powerup(text, text) from public, anon;
grant execute on function public.use_powerup(text, text) to authenticated;

-- buy_item (satuan, permanen) TIDAK lagi menjual power-up: power-up consumable dibeli per jumlah lewat buy_powerup.
-- (Kunci ledger buy_item = item#(qty+1) akan bentrok begitu stok bisa berkurang.) Selain itu fungsinya sama dengan 202611110002.
create or replace function public.buy_item(p_item_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid  uuid := auth.uid();
  v_it   public.item_catalog;
  v_res  jsonb;
  v_have int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_it from public.item_catalog where id = p_item_id;
  if not found or v_it.starter or v_it.price_coins is null or v_it.kind = 'powerup' then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;   -- serialisasi: tidak ada beli ganda/balapan

  select qty into v_have from public.player_inventory where user_id = v_uid and item_id = p_item_id;
  if v_have is not null and not v_it.stackable then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
  end if;

  begin
    v_res := public._wallet_apply(v_uid, -v_it.price_coins, 0, 'buy',
               case when v_it.stackable then p_item_id || '#' || (coalesce(v_have, 0) + 1) else p_item_id end);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then
      return jsonb_build_object('ok', false, 'reason', 'saldo-kurang',
        'kurang', v_it.price_coins - (select coins from public.player_wallet where user_id = v_uid));
    end if;
    raise;
  end;
  if (v_res ->> 'duplicate')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
  end if;

  insert into public.player_inventory(user_id, item_id) values (v_uid, p_item_id)
    on conflict (user_id, item_id) do update set qty = public.player_inventory.qty + 1;
  return jsonb_build_object('ok', true, 'item', p_item_id, 'spent', v_it.price_coins,
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.buy_item(text) from public, anon;
grant execute on function public.buy_item(text) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611240001_leave_room_random_host.sql
-- ---------------------------------------------------------------------------
-- Host keluar room: host baru dipilih ACAK di antara pemain asli (bukan bot) yang masih di dalam room,
-- bukan lagi selalu pemain pertama. Tidak ada pemain asli tersisa = room dihapus.
-- Perubahan host ditulis di baris game_rooms (host_id + players[].kind), sehingga langganan realtime
-- langsung mengabarkan ke semua klien tanpa perlu refresh.
create or replace function public.leave_game_room(p_room_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_room public.game_rooms;
  v_players jsonb;
  v_new_host uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id for update;
  if not found then return false; end if;
  if v_room.status = 'playing' then raise exception 'GAME_IN_PROGRESS'; end if;
  if not (v_room.players @> jsonb_build_array(jsonb_build_object('id', v_uid::text))) then
    raise exception 'ROOM_ACCESS_DENIED';
  end if;

  select coalesce(jsonb_agg(p order by ord), '[]'::jsonb) into v_players
  from jsonb_array_elements(v_room.players) with ordinality as e(p, ord)
  where p->>'id' <> v_uid::text;

  if jsonb_array_length(v_players) = 0 then
    delete from public.game_rooms where id = p_room_id;
    return true;
  end if;

  if v_room.host_id = v_uid then
    select (p->>'id')::uuid into v_new_host
    from jsonb_array_elements(v_players) as e(p)
    where coalesce(p->>'kind', '') <> 'bot'
    order by random() limit 1;
    if v_new_host is null then
      delete from public.game_rooms where id = p_room_id;   -- hanya bot yang tersisa
      return true;
    end if;
    v_players := (
      select jsonb_agg(case when p->>'id' = v_new_host::text
        then jsonb_set(p, '{kind}', '"host"'::jsonb, true)
        else p end order by ord)
      from jsonb_array_elements(v_players) with ordinality as e(p, ord)
    );
  else
    v_new_host := v_room.host_id;
  end if;

  update public.game_rooms
  set players = v_players, host_id = v_new_host, revision = revision + 1, updated_at = now()
  where id = p_room_id;
  return true;
end;
$$;

grant execute on function public.leave_game_room(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611250001_revoke_public_rpc.sql
-- ---------------------------------------------------------------------------
-- Hardening: RPC sosial & room hanya untuk pengguna login (authenticated). Default Postgres memberi EXECUTE ke PUBLIC,
-- sehingga role anon masih bisa memanggilnya. Fungsi sudah memeriksa auth.uid(); ini lapisan tambahan. Idempoten.
revoke all on function public.remove_friend(uuid) from public, anon;
revoke all on function public.send_friend_request(uuid, text, text, text) from public, anon;
revoke all on function public.accept_friend_request(uuid, text) from public, anon;
revoke all on function public.decline_friend_request(uuid) from public, anon;
revoke all on function public.exit_game_room(uuid) from public, anon;
revoke all on function public.set_game_room_slots(uuid, integer) from public, anon;
grant execute on function public.remove_friend(uuid) to authenticated;
grant execute on function public.send_friend_request(uuid, text, text, text) to authenticated;
grant execute on function public.accept_friend_request(uuid, text) to authenticated;
grant execute on function public.decline_friend_request(uuid) to authenticated;
grant execute on function public.exit_game_room(uuid) to authenticated;
grant execute on function public.set_game_room_slots(uuid, integer) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611260001_player_mail.sql
-- ---------------------------------------------------------------------------
-- Mail (kotak masuk) otoritatif server. Surat HANYA dibuat server/admin; klien hanya membaca, menandai dibaca, mengklaim, menghapus.
-- Hadiah (coin/gem) masuk ke dompet lewat _wallet_apply (idempoten per surat) -> tidak bisa diklaim dua kali.
-- Pengiriman: select public._mail_send(<user_id>, 'reward'|'system', judul, isi, coin, gem, dedupe_key, kedaluwarsa)  -- lewat SQL Editor / RPC lain di server.
-- Kirim ke semua pemain: select public._mail_send_all(judul, isi, coin, gem, dedupe_key, kedaluwarsa)  (dedupe_key wajib -> aman dijalankan ulang).
-- Idempoten (create ... if not exists / create or replace).

create table if not exists public.player_mail (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users(id) on delete cascade,
  kind         text not null check (kind in ('reward', 'system')),
  title        text not null check (char_length(title) between 1 and 80),
  body         text not null check (char_length(body)  between 1 and 500),
  reward_coins bigint not null default 0 check (reward_coins between 0 and 1000000),
  reward_gems  bigint not null default 0 check (reward_gems  between 0 and 10000),
  dedupe_key   text check (dedupe_key is null or char_length(dedupe_key) between 1 and 80),
  created_at   timestamptz not null default now(),
  expires_at   timestamptz,
  read_at      timestamptz,
  claimed_at   timestamptz,
  deleted_at   timestamptz,   -- hapus = tandai (bukan buang baris): dedupe_key tetap tercatat, surat sambutan tidak muncul lagi
  check ((kind = 'reward') = (reward_coins > 0 or reward_gems > 0)),
  check (claimed_at is null or kind = 'reward')
);
create unique index if not exists player_mail_dedupe_uq on public.player_mail (user_id, dedupe_key) where dedupe_key is not null;
create index if not exists player_mail_user_idx on public.player_mail (user_id, created_at desc) where deleted_at is null;
alter table public.player_mail enable row level security;
revoke all on public.player_mail from anon, authenticated;   -- semua akses lewat RPC

-- ============ Fungsi internal (TIDAK bisa dipanggil klien) ============
-- Kirim satu surat. Return id surat, atau NULL bila dedupe_key itu sudah pernah dipakai untuk pemain ini.
-- Pemangkasan: surat sudah dibaca & selesai (sistem, atau hadiah sudah diklaim) di luar 99 terbaru ditandai terhapus. Surat belum dibaca / hadiah tertunda tidak pernah dipangkas.
create or replace function public._mail_send(
  p_user uuid, p_kind text, p_title text, p_body text,
  p_coins bigint default 0, p_gems bigint default 0, p_dedupe text default null, p_expires timestamptz default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if p_user is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.player_mail set deleted_at = now()
   where id in (
     select id from public.player_mail
      where user_id = p_user and deleted_at is null and read_at is not null and (kind = 'system' or claimed_at is not null)
      order by created_at desc offset 99);
  insert into public.player_mail(user_id, kind, title, body, reward_coins, reward_gems, dedupe_key, expires_at)
  values (p_user, p_kind, p_title, p_body, coalesce(p_coins, 0), coalesce(p_gems, 0), p_dedupe, p_expires)
  on conflict (user_id, dedupe_key) where dedupe_key is not null do nothing
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public._mail_send(uuid, text, text, text, bigint, bigint, text, timestamptz) from public, anon, authenticated;

-- Kirim ke semua akun yang punya dompet. dedupe_key WAJIB. Return jumlah surat baru. (Tidak memangkas kotak masuk.)
create or replace function public._mail_send_all(
  p_title text, p_body text, p_coins bigint default 0, p_gems bigint default 0, p_dedupe text default null, p_expires timestamptz default null
) returns integer
language plpgsql security definer set search_path = public as $$
declare v_n integer;
begin
  if p_dedupe is null then raise exception 'DEDUPE_REQUIRED'; end if;
  insert into public.player_mail(user_id, kind, title, body, reward_coins, reward_gems, dedupe_key, expires_at)
  select w.user_id, case when coalesce(p_coins, 0) > 0 or coalesce(p_gems, 0) > 0 then 'reward' else 'system' end,
         p_title, p_body, coalesce(p_coins, 0), coalesce(p_gems, 0), p_dedupe, p_expires
    from public.player_wallet w
  on conflict (user_id, dedupe_key) where dedupe_key is not null do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke all on function public._mail_send_all(text, text, bigint, bigint, text, timestamptz) from public, anon, authenticated;

-- ============ RPC untuk klien (hanya authenticated) ============
-- Ringkas untuk titik merah Mail di lobby.
create or replace function public.mail_summary() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  return (select jsonb_build_object('ok', true,
            'unread',  count(*) filter (where read_at is null),
            'pending', count(*) filter (where kind = 'reward' and claimed_at is null))
            from public.player_mail
           where user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now()));
end;
$$;
revoke all on function public.mail_summary() from public, anon;
grant execute on function public.mail_summary() to authenticated;

-- Daftar surat (terbaru di atas). Surat sambutan dibuat sekali per akun saat kotak masuk pertama dibuka.
create or replace function public.mail_list(p_limit int default 50) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_lim int := least(greatest(coalesce(p_limit, 50), 1), 100); v_mails jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._mail_send(v_uid, 'system', 'Selamat datang di Dragon Roll',
    'Lempar dadu, kalahkan lawan, dan kumpulkan koleksi karakter. Selamat bersenang-senang!', 0, 0, 'welcome', null);
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', id, 'kind', kind, 'title', title, 'body', body,
           'coins', reward_coins, 'gems', reward_gems,
           'at', created_at, 'expires_at', expires_at,
           'read', read_at is not null, 'claimed', claimed_at is not null) order by created_at desc, id), '[]'::jsonb)
    into v_mails
    from (select * from public.player_mail
           where user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now())
           order by created_at desc, id limit v_lim) t;
  return jsonb_build_object('ok', true, 'mails', v_mails,
    'unread',  (select count(*) from public.player_mail where user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now()) and read_at is null),
    'pending', (select count(*) from public.player_mail where user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now()) and kind = 'reward' and claimed_at is null));
end;
$$;
revoke all on function public.mail_list(int) from public, anon;
grant execute on function public.mail_list(int) to authenticated;

create or replace function public.mail_read(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_n int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.player_mail set read_at = coalesce(read_at, now())
   where id = p_id and user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now());
  get diagnostics v_n = row_count;
  if v_n = 0 then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.mail_read(uuid) from public, anon;
grant execute on function public.mail_read(uuid) to authenticated;

create or replace function public.mail_read_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_n int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  update public.player_mail set read_at = now()
   where user_id = v_uid and deleted_at is null and read_at is null and (expires_at is null or expires_at > now());
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'count', v_n);
end;
$$;
revoke all on function public.mail_read_all() from public, anon;
grant execute on function public.mail_read_all() to authenticated;

-- Klaim satu hadiah. Kunci idempoten dompet = id surat ('mail', <id>): klaim ganda mustahil walau dipanggil bersamaan.
create or replace function public.mail_claim(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_m public.player_mail; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;          -- serialisasi klaim per akun
  select * into v_m from public.player_mail where id = p_id and user_id = v_uid and deleted_at is null for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  if v_m.kind <> 'reward' then return jsonb_build_object('ok', false, 'reason', 'tanpa-hadiah'); end if;
  if v_m.claimed_at is not null then return jsonb_build_object('ok', false, 'reason', 'sudah-diklaim'); end if;
  if v_m.expires_at is not null and v_m.expires_at <= now() then return jsonb_build_object('ok', false, 'reason', 'kedaluwarsa'); end if;
  v_res := public._wallet_apply(v_uid, v_m.reward_coins, v_m.reward_gems, 'mail', v_m.id::text);
  update public.player_mail set claimed_at = now(), read_at = coalesce(read_at, now()) where id = v_m.id;
  return jsonb_build_object('ok', true, 'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint,
                            'reward', jsonb_build_object('coins', v_m.reward_coins, 'gems', v_m.reward_gems));
end;
$$;
revoke all on function public.mail_claim(uuid) from public, anon;
grant execute on function public.mail_claim(uuid) to authenticated;

-- Klaim semua hadiah tertunda (maks. 100 surat sekali panggil, tertua dulu).
create or replace function public.mail_claim_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_m public.player_mail; v_n int := 0; v_c bigint := 0; v_g bigint := 0; v_w public.player_wallet;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  for v_m in
    select * from public.player_mail
     where user_id = v_uid and deleted_at is null and kind = 'reward' and claimed_at is null and (expires_at is null or expires_at > now())
     order by created_at, id limit 100 for update
  loop
    perform public._wallet_apply(v_uid, v_m.reward_coins, v_m.reward_gems, 'mail', v_m.id::text);
    update public.player_mail set claimed_at = now(), read_at = coalesce(read_at, now()) where id = v_m.id;
    v_n := v_n + 1; v_c := v_c + v_m.reward_coins; v_g := v_g + v_m.reward_gems;
  end loop;
  if v_n = 0 then return jsonb_build_object('ok', false, 'reason', 'tidak-ada-hadiah'); end if;
  select * into v_w from public.player_wallet where user_id = v_uid;
  return jsonb_build_object('ok', true, 'count', v_n, 'coins', v_w.coins, 'gems', v_w.gems,
                            'reward', jsonb_build_object('coins', v_c, 'gems', v_g));
end;
$$;
revoke all on function public.mail_claim_all() from public, anon;
grant execute on function public.mail_claim_all() to authenticated;

-- Hapus surat (ditandai). Surat dengan hadiah yang belum diklaim TIDAK bisa dihapus: hadiah tidak hilang tanpa sengaja.
create or replace function public.mail_delete(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_m public.player_mail;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_m from public.player_mail where id = p_id and user_id = v_uid and deleted_at is null for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  if v_m.kind = 'reward' and v_m.claimed_at is null and (v_m.expires_at is null or v_m.expires_at > now()) then
    return jsonb_build_object('ok', false, 'reason', 'hadiah-belum-diklaim');
  end if;
  update public.player_mail set deleted_at = now(), read_at = coalesce(read_at, now()) where id = v_m.id;
  return jsonb_build_object('ok', true);
end;
$$;
revoke all on function public.mail_delete(uuid) from public, anon;
grant execute on function public.mail_delete(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611270001_economy_phase1_login_firstjoin_box.sql
-- ---------------------------------------------------------------------------
-- Ekonomi fase 1 (lihat EKONOMI_PLAN.md 4.6 dan 4.9). Idempotent (create or replace).
--   1. Login 7 hari baru: tanpa dadu/skin, nominal lebih kecil. Mystery Box (hari 3) kini bisa dibuka.
--   2. open_mystery_box(): memakai 1 box, hadiah acak (koin/gem) ditentukan SERVER.
--   3. Hadiah first join: surat reward 500 koin + 20 gem untuk akun BARU (dibuat sejak c_cutoff), sekali per akun (dedupe 'first-join').
-- Akun lama tidak mendapat first join (hanya surat sambutan lama seperti sebelumnya).
--
-- Tabel hadiah login (= array R di dailyreward.html):
--   1: 300 koin | 2: 500 koin | 3: Mystery Box | 4: 5 gem | 5: 800 koin | 6: 10 gem | 7: 2.000 koin + 15 gem

create or replace function public.claim_daily_reward() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid   uuid := auth.uid();
  v_today date := public._wib_today();
  v_r     public.player_daily_reward;
  v_idx   int;
  v_dc    bigint := 0;
  v_dg    bigint := 0;
  v_type  text;
  v_res   jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;    -- serialisasi klaim per akun
  insert into public.player_daily_reward(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_r from public.player_daily_reward where user_id = v_uid for update;

  if v_r.last_claim_date = v_today then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim', 'seconds_to_reset', public._secs_to_wib_reset());
  end if;

  v_idx := public._daily_effective_claimed(v_r.claimed, v_r.last_claim_date);   -- 0..6

  case v_idx
    when 0 then v_type := 'coin'; v_dc := 300;
    when 1 then v_type := 'coin'; v_dc := 500;
    when 2 then v_type := 'box';
    when 3 then v_type := 'gem';  v_dg := 5;
    when 4 then v_type := 'coin'; v_dc := 800;
    when 5 then v_type := 'gem';  v_dg := 10;
    else        v_type := 'mix';  v_dc := 2000; v_dg := 15;
  end case;

  -- Kunci idempoten per tanggal WIB: klaim kedua di hari yang sama tidak mungkin, walau logika streak salah.
  v_res := public._wallet_apply(v_uid, v_dc, v_dg, 'daily', v_today::text);
  if (v_res ->> 'duplicate')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim', 'seconds_to_reset', public._secs_to_wib_reset());
  end if;

  update public.player_daily_reward
     set claimed = v_idx + 1, last_claim_date = v_today, box = box + (case when v_type = 'box' then 1 else 0 end),
         updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'day', v_idx + 1, 'type', v_type, 'item', null, 'duplicate', false,
                            'coins', v_dc, 'gems', v_dg, 'box', v_type = 'box',
                            'wallet_coins', (v_res ->> 'coins')::bigint, 'wallet_gems', (v_res ->> 'gems')::bigint,
                            'seconds_to_reset', public._secs_to_wib_reset());
end;
$$;
revoke all on function public.claim_daily_reward() from public, anon;
grant execute on function public.claim_daily_reward() to authenticated;

-- Buka 1 Mystery Box. Peluang (per 100): 40% 500 koin | 30% 1.000 koin | 15% 2.000 koin | 10% 3 gem | 4% 8 gem | 1% 20 gem.
-- Nilai harapan ±1,0 rb koin + ±0,5 gem. Hasil diundi di server; kunci idempoten dompet = id acak per pembukaan.
create or replace function public.open_mystery_box() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_r   public.player_daily_reward;
  v_n   int := floor(random() * 100)::int;      -- 0..99
  v_dc  bigint := 0;
  v_dg  bigint := 0;
  v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select * into v_r from public.player_daily_reward where user_id = v_uid for update;
  if not found or v_r.box <= 0 then
    return jsonb_build_object('ok', false, 'reason', 'tidak-ada-box');
  end if;

  if    v_n < 40 then v_dc := 500;
  elsif v_n < 70 then v_dc := 1000;
  elsif v_n < 85 then v_dc := 2000;
  elsif v_n < 95 then v_dg := 3;
  elsif v_n < 99 then v_dg := 8;
  else                v_dg := 20;
  end if;

  v_res := public._wallet_apply(v_uid, v_dc, v_dg, 'mystery_box', gen_random_uuid()::text);
  update public.player_daily_reward set box = box - 1, updated_at = now() where user_id = v_uid;

  return jsonb_build_object('ok', true, 'coins', v_dc, 'gems', v_dg, 'box', v_r.box - 1,
                            'wallet_coins', (v_res ->> 'coins')::bigint, 'wallet_gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.open_mystery_box() from public, anon;
grant execute on function public.open_mystery_box() to authenticated;

-- mail_list: surat sambutan lama tetap; akun BARU juga mendapat hadiah first join (sekali, dedupe 'first-join').
create or replace function public.mail_list(p_limit int default 50) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_lim int := least(greatest(coalesce(p_limit, 50), 1), 100); v_mails jsonb;
  c_cutoff constant timestamptz := timestamptz '2026-11-13 00:00:00+07';   -- akun dibuat sejak ini = akun baru
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._mail_send(v_uid, 'system', 'Selamat datang di Dragon Roll',
    'Lempar dadu, kalahkan lawan, dan kumpulkan koleksi karakter. Selamat bersenang-senang!', 0, 0, 'welcome', null);
  if exists (select 1 from auth.users u where u.id = v_uid and u.created_at >= c_cutoff) then
    perform public._mail_send(v_uid, 'reward', 'Hadiah Pemain Baru',
      'Terima kasih sudah bergabung! Ini bekal awalmu. Emerald bisa dipakai untuk membuka tambang.', 500, 20, 'first-join', null);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', id, 'kind', kind, 'title', title, 'body', body,
           'coins', reward_coins, 'gems', reward_gems,
           'at', created_at, 'expires_at', expires_at,
           'read', read_at is not null, 'claimed', claimed_at is not null) order by created_at desc, id), '[]'::jsonb)
    into v_mails
    from (select * from public.player_mail
           where user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now())
           order by created_at desc, id limit v_lim) t;
  return jsonb_build_object('ok', true, 'mails', v_mails,
    'unread',  (select count(*) from public.player_mail where user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now()) and read_at is null),
    'pending', (select count(*) from public.player_mail where user_id = v_uid and deleted_at is null and (expires_at is null or expires_at > now()) and kind = 'reward' and claimed_at is null));
end;
$$;
revoke all on function public.mail_list(int) from public, anon;
grant execute on function public.mail_list(int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611270002_economy_phase2_quests_achievements.sql
-- ---------------------------------------------------------------------------
-- Ekonomi fase 2 (EKONOMI_PLAN.md 4.7 dan 4.8). Idempotent.
--   1. Misi harian jadi 8. Misi baru (dadu/tangga/naga/peti/skill) dihitung SERVER dari selisih counter seumur hidup
--      (player_stats) terhadap baseline yang dicatat saat hari WIB berganti -> klien tidak melaporkan apa pun untuk misi ini.
--      Hadiah: 100/150/250/120/120/200/120/120 koin = 1.180. Bonus semua selesai: 300 koin + 3 gem.
--   2. Achievement: target dan hadiah naik per kelas kesulitan; 'papan' -> Penyelesai Misi, 'skin' -> Kolektor (total koleksi);
--      baru: Pemburu Boss, Teman, Level. Nominal klaim tetap dihitung server (claim_achievement).

-- ============ 1. Misi harian ============
alter table public.player_stats add column if not exists quests_done int not null default 0 check (quests_done >= 0);
alter table public.player_quest add column if not exists base jsonb not null default '{}'::jsonb;

-- Definisi misi (urutan tampil). Nominal HANYA di sini.
create or replace function public._quest_defs() returns table(ord int, id text, goal int, reward int)
language sql immutable as $$
  select * from (values
    (1, 'login',  1, 100), (2, 'play', 1, 150), (3, 'win', 3, 250),
    (4, 'dice',  30, 120), (5, 'ladder', 5, 120), (6, 'dragon', 3, 200), (7, 'chest', 3, 120), (8, 'skill', 3, 120)
  ) v(ord, id, goal, reward)
$$;
revoke all on function public._quest_defs() from public, anon, authenticated;

-- Counter seumur hidup yang dipakai misi turunan.
create or replace function public._quest_stats(p_user uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'dice',   coalesce(s.dice_rolls, 0), 'ladder', coalesce(s.ladders, 0), 'dragon', coalesce(s.dragon_hits, 0),
    'chest',  coalesce(s.chests, 0),     'skill',  coalesce(s.skills_used, 0))
  from (select 1) x left join public.player_stats s on s.user_id = p_user
$$;
revoke all on function public._quest_stats(uuid) from public, anon, authenticated;

create or replace function public._quest_roll(p_user uuid) returns public.player_quest
language plpgsql security definer set search_path = public as $$
declare v_q public.player_quest; v_today date := public._wib_today();
begin
  insert into public.player_quest(user_id, day) values (p_user, v_today) on conflict (user_id) do nothing;
  update public.player_quest
     set day = v_today, prog_login = 0, prog_play = 0, prog_win = 0, claimed = '{}', bonus = false,
         base = public._quest_stats(p_user), updated_at = now()
   where user_id = p_user and day <> v_today;
  update public.player_quest set base = public._quest_stats(p_user)       -- baris baru / baris hari ini dari sebelum migrasi ini
   where user_id = p_user and base = '{}'::jsonb;
  select * into v_q from public.player_quest where user_id = p_user for update;
  return v_q;
end;
$$;
revoke all on function public._quest_roll(uuid) from public, anon, authenticated;

-- Progres satu misi (sudah dibatasi tujuan).
create or replace function public._quest_prog(p_q public.player_quest, p_id text, p_goal int, p_now jsonb) returns int
language sql stable as $$
  select least(p_goal, case p_id
    when 'login' then p_q.prog_login when 'play' then p_q.prog_play when 'win' then p_q.prog_win
    else greatest(0, coalesce((p_now ->> p_id)::int, 0) - coalesce((p_q.base ->> p_id)::int, 0)) end)
$$;
revoke all on function public._quest_prog(public.player_quest, text, int, jsonb) from public, anon, authenticated;

create or replace function public._quest_json(p_q public.player_quest) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_now jsonb := public._quest_stats(p_q.user_id); v_list jsonb; v_all boolean;
begin
  select jsonb_agg(jsonb_build_object('id', d.id, 'goal', d.goal, 'reward', d.reward,
           'progress', public._quest_prog(p_q, d.id, d.goal, v_now),
           'status', case when d.id = any(p_q.claimed) then 'claimed'
                          when public._quest_prog(p_q, d.id, d.goal, v_now) >= d.goal then 'ready' else 'todo' end) order by d.ord),
         bool_and(d.id = any(p_q.claimed))
    into v_list, v_all
    from public._quest_defs() d;
  return jsonb_build_object('day', p_q.day, 'seconds_to_reset', public._secs_to_wib_reset(), 'quests', v_list,
    'bonus', jsonb_build_object('reward', 300, 'gems', 3,
      'status', case when p_q.bonus then 'claimed' when v_all then 'ready' else 'locked' end));
end;
$$;
revoke all on function public._quest_json(public.player_quest) from public, anon, authenticated;

-- quest_track tetap hanya untuk login/play/win (isi fungsi sama dengan sebelumnya).

create or replace function public.quest_claim(p_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_q public.player_quest; v_d record; v_w jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_d from public._quest_defs() where id = p_id;
  if not found then raise exception 'BAD_QUEST_ID'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);

  if p_id = any(v_q.claimed) then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  if public._quest_prog(v_q, v_d.id, v_d.goal, public._quest_stats(v_uid)) < v_d.goal then
    return jsonb_build_object('ok', false, 'reason', 'belum-selesai');
  end if;

  v_w := public._wallet_apply(v_uid, v_d.reward, 0, 'quest', v_q.day::text || ':' || p_id);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  update public.player_quest set claimed = array_append(claimed, p_id), updated_at = now() where user_id = v_uid;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats set quests_done = quests_done + 1 where user_id = v_uid;
  return jsonb_build_object('ok', true, 'id', p_id, 'coins', v_d.reward,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.quest_claim(text) from public, anon;
grant execute on function public.quest_claim(text) to authenticated;

create or replace function public.quest_claim_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_q public.player_quest; v_d record; v_now jsonb; v_sum bigint := 0; v_n int := 0; v_w jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_q := public._quest_roll(v_uid);
  v_now := public._quest_stats(v_uid);
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;

  for v_d in select * from public._quest_defs() order by ord loop
    continue when v_d.id = any(v_q.claimed);
    continue when public._quest_prog(v_q, v_d.id, v_d.goal, v_now) < v_d.goal;
    v_w := public._wallet_apply(v_uid, v_d.reward, 0, 'quest', v_q.day::text || ':' || v_d.id);
    if not (v_w ->> 'duplicate')::boolean then
      v_sum := v_sum + v_d.reward; v_n := v_n + 1;
      update public.player_quest set claimed = array_append(claimed, v_d.id), updated_at = now() where user_id = v_uid;
      update public.player_stats set quests_done = quests_done + 1 where user_id = v_uid;
    end if;
  end loop;

  if v_n = 0 then return jsonb_build_object('ok', false, 'reason', 'tidak-ada-yang-siap'); end if;
  return jsonb_build_object('ok', true, 'count', v_n, 'coins', v_sum,
                            'wallet_coins', (select coins from public.player_wallet where user_id = v_uid),
                            'wallet_gems',  (select gems  from public.player_wallet where user_id = v_uid));
end;
$$;
revoke all on function public.quest_claim_all() from public, anon;
grant execute on function public.quest_claim_all() to authenticated;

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
  return jsonb_build_object('ok', true, 'coins', 300, 'gems', 3,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.quest_claim_bonus() from public, anon;
grant execute on function public.quest_claim_bonus() to authenticated;

-- ============ 2. Achievement ============
-- Nilai statistik baru dihitung server (juga dipakai get_my_profile). 'collection' = dadu+frame+aura+skin yang dimiliki.
create or replace function public._ach_extra(p_user uuid, p_stat text) returns bigint
language sql stable security definer set search_path = public as $$
  select case p_stat
    when 'collection' then (select count(*) from public.player_inventory i join public.item_catalog c on c.id = i.item_id
                             where i.user_id = p_user and c.kind in ('dice', 'frame', 'aura', 'skin'))
    when 'boss_wins'  then (select count(*) from public.wallet_ledger where user_id = p_user and reason = 'boss')
    when 'friends'    then (select count(*) from public.friendships where user_id = p_user)
    when 'emerald'    then coalesce((select gems from public.player_wallet where user_id = p_user), 0)
    else 0 end::bigint
$$;
revoke all on function public._ach_extra(uuid, text) from public, anon, authenticated;

-- player_stat_value: tambah quests_done dan level.
create or replace function public.player_stat_value(s public.player_stats, p_stat text)
returns bigint language sql immutable as $$
  select case p_stat
    when 'chests'            then s.chests
    when 'dragon_hits'       then s.dragon_hits
    when 'plays'             then s.plays
    when 'wins'              then s.wins
    when 'ladders'           then s.ladders
    when 'snakes'            then s.snakes
    when 'skills_used'       then s.skills_used
    when 'dice_rolls'        then s.dice_rolls
    when 'best_login_streak' then s.best_login_streak
    when 'best_streak'       then s.best_streak
    when 'skill_wins'        then cardinality(s.skill_wins)
    when 'quests_done'       then s.quests_done
    when 'level'             then s.level
    else 0
  end::bigint;
$$;

-- Kelas hadiah: mudah / sedang / sulit / legendaris = koin {1,2,3 bintang} dan gem {1,2,3 bintang}.
update public.achievement_defs set source = 'server', tiers = '{10,100,1000}',   reward_coins = '{500,2000,6000}',    reward_gems = '{1,5,15}'  where id = 'peti';
update public.achievement_defs set source = 'server', tiers = '{10,50,500}',     reward_coins = '{1000,4000,12000}',  reward_gems = '{3,10,30}' where id = 'naga';
update public.achievement_defs set source = 'server', tiers = '{10,100,1000}',   reward_coins = '{500,2000,6000}',    reward_gems = '{1,5,15}'  where id = 'aktif';
update public.achievement_defs set source = 'server', tiers = '{5,50,500}',      reward_coins = '{1000,4000,12000}',  reward_gems = '{3,10,30}' where id = 'menang';
update public.achievement_defs set source = 'server', tiers = '{25,250,2500}',   reward_coins = '{500,2000,6000}',    reward_gems = '{1,5,15}'  where id = 'tangga';
update public.achievement_defs set source = 'server', tiers = '{25,250,2500}',   reward_coins = '{300,1000,3000}',    reward_gems = '{0,2,5}'   where id = 'ular';
update public.achievement_defs set source = 'server', tiers = '{25,250,2500}',   reward_coins = '{500,2000,6000}',    reward_gems = '{1,5,15}'  where id = 'skill';
update public.achievement_defs set source = 'server', tiers = '{100,1000,10000}', reward_coins = '{500,2000,6000}',   reward_gems = '{1,5,15}'  where id = 'dadu';
update public.achievement_defs set source = 'server', tiers = '{7,30,100}',      reward_coins = '{1000,4000,12000}',  reward_gems = '{3,10,30}' where id = 'login';
update public.achievement_defs set source = 'server', tiers = '{3,7,15}',        reward_coins = '{1000,4000,12000}',  reward_gems = '{3,10,30}' where id = 'streak';
update public.achievement_defs set source = 'server', tiers = '{5,25,100}',      reward_coins = '{1000,4000,12000}',  reward_gems = '{3,10,30}' where id = 'strategi';
update public.achievement_defs set source = 'server', tiers = '{50,500,5000}',   reward_coins = '{500,2000,6000}',    reward_gems = '{1,5,15}'  where id = 'emerald';
update public.achievement_defs set source = 'server', tiers = '{500,1000,2000}', reward_coins = '{2000,8000,25000}',  reward_gems = '{5,25,75}' where id = 'legenda';
-- 'papan' (duplikat Pemain Aktif) -> Penyelesai Misi; 'skin' (mustahil: hanya 6 skin) -> Kolektor total koleksi.
update public.achievement_defs set source = 'server', stat = 'quests_done', tiers = '{10,100,500}', reward_coins = '{500,2000,6000}', reward_gems = '{1,5,15}' where id = 'papan';
update public.achievement_defs set source = 'server', stat = 'collection',  tiers = '{5,15,30}',   reward_coins = '{500,2000,6000}', reward_gems = '{1,5,15}' where id = 'skin';
insert into public.achievement_defs (id, source, stat, tiers, reward_coins, reward_gems, sort) values
  ('boss',  'server', 'boss_wins', '{10,100,500}', '{1000,4000,12000}', '{3,10,30}', 16),
  ('teman', 'server', 'friends',   '{1,5,20}',     '{300,1000,3000}',   '{0,2,5}',   17),
  ('level', 'server', 'level',     '{5,20,50}',    '{500,2000,6000}',   '{1,5,15}',  18)
on conflict (id) do update set source = excluded.source, stat = excluded.stat, tiers = excluded.tiers,
  reward_coins = excluded.reward_coins, reward_gems = excluded.reward_gems, sort = excluded.sort;

-- claim_achievement: nilai dihitung server; stat tambahan lewat _ach_extra. Signature tidak berubah.
create or replace function public.claim_achievement(p_id text, p_client_value bigint default null)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid   uuid := auth.uid();
  v_def   public.achievement_defs;
  v_s     public.player_stats;
  v_val   bigint;
  v_stars int;
  v_cl    int;
  v_coins int := 0;
  v_gems  int := 0;
  v_w     jsonb;
  i int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_def from public.achievement_defs where id = p_id;
  if not found then raise exception 'BAD_ACHIEVEMENT'; end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid;

  v_val := case when v_def.stat in ('collection', 'boss_wins', 'friends', 'emerald') then public._ach_extra(v_uid, v_def.stat)
                else public.player_stat_value(v_s, v_def.stat) end;
  select count(*) into v_stars from unnest(v_def.tiers) t where v_val >= t;

  insert into public.player_achievement_claims(user_id, achievement_id) values (v_uid, p_id)
    on conflict do nothing;
  select claimed into v_cl from public.player_achievement_claims
    where user_id = v_uid and achievement_id = p_id for update;

  if v_cl >= v_stars then
    return jsonb_build_object('ok', false, 'reason', 'nothing_to_claim', 'stars', v_stars, 'claimed', v_cl);
  end if;

  for i in (v_cl + 1)..v_stars loop
    v_coins := v_coins + v_def.reward_coins[i];
    v_gems  := v_gems  + v_def.reward_gems[i];
  end loop;

  update public.player_achievement_claims set claimed = v_stars, updated_at = now()
    where user_id = v_uid and achievement_id = p_id;

  perform public._wallet_ensure(v_uid);
  v_w := public._wallet_apply(v_uid, v_coins, v_gems, 'achievement', p_id || ':' || v_cl || '-' || v_stars);

  return jsonb_build_object('ok', true, 'stars', v_stars, 'claimed', v_stars, 'coins', v_coins, 'gems', v_gems,
                            'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.claim_achievement(text, bigint) from public, anon;
grant execute on function public.claim_achievement(text, bigint) to authenticated;

-- get_my_profile: counters tambahan untuk tampilan achievement (collection, boss_wins, friends, quests_done, level sudah ada).
create or replace function public.get_my_profile()
returns jsonb
language plpgsql stable security definer set search_path = public, auth as $$
declare
  v_uid  uuid := auth.uid();
  v_s    public.player_stats;
  v_rank bigint;
  v_claims jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_s from public.player_stats where user_id = v_uid;
  if not found then
    return jsonb_build_object('exists', false);
  end if;

  if v_s.plays > 0 then
    select count(*) + 1 into v_rank
    from public.player_stats o
    where o.plays > 0
      and (o.points > v_s.points or (o.points = v_s.points and o.wins > v_s.wins));
  end if;

  select coalesce(jsonb_object_agg(achievement_id, claimed), '{}'::jsonb) into v_claims
  from public.player_achievement_claims where user_id = v_uid;

  return jsonb_build_object(
    'exists', true,
    'name', v_s.name, 'level', v_s.level, 'xp', v_s.xp,
    'plays', v_s.plays, 'wins', v_s.wins, 'losses', v_s.plays - v_s.wins,
    'win_rate', case when v_s.plays > 0 then floor(v_s.wins * 100.0 / v_s.plays) else 0 end,
    'streak', v_s.streak, 'best_streak', v_s.best_streak,
    'points', v_s.points, 'week_points', case when v_s.week_key = (date_trunc('week', now() at time zone 'utc'))::date then v_s.week_points else 0 end,
    'rank', v_rank,
    'counters', jsonb_build_object(
      'chests', v_s.chests, 'dragon_hits', v_s.dragon_hits, 'ladders', v_s.ladders,
      'snakes', v_s.snakes, 'skills_used', v_s.skills_used, 'dice_rolls', v_s.dice_rolls,
      'login_days', v_s.login_days, 'login_streak', v_s.login_streak, 'best_login_streak', v_s.best_login_streak,
      'skill_wins', cardinality(v_s.skill_wins), 'missions_done', v_s.missions_done, 'events_joined', v_s.events_joined,
      'quests_done', v_s.quests_done, 'collection', public._ach_extra(v_uid, 'collection'),
      'boss_wins', public._ach_extra(v_uid, 'boss_wins'), 'friends', public._ach_extra(v_uid, 'friends'),
      'emerald', public._ach_extra(v_uid, 'emerald')),
    'claims', v_claims
  );
end;
$$;
revoke all on function public.get_my_profile() from public, anon;
grant execute on function public.get_my_profile() to authenticated;


-- PRA-2: seed lama (di atas) bisa meninggalkan item bergem dengan price_coins terisi; rapikan sebelum aturan 'satu mata uang' dipasang.
-- (Harga akhir ditulis ulang oleh seed tier di migrasi berikut ini.)
do $pra2$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'item_catalog' and column_name = 'price_gems') then
    update public.item_catalog set price_coins = null where price_gems is not null and price_coins is not null;
  end if;
end $pra2$;

-- ---------------------------------------------------------------------------
-- >>> 202611280001_economy_phase3_gems.sql
-- ---------------------------------------------------------------------------
-- Ekonomi fase 3: harga emerald (tier atas), tier berharga landai, tambang dibeli emerald, kurs seragam, hadiah boss online.
-- Aman dijalankan ulang (create or replace / update). Data pemain tidak diubah: hanya harga & biaya ke depan.
-- JANGAN edit blok seed tangan: jalankan node tools/wallet/gen-item-seed.js --write.

-- 1. Kolom harga emerald. Satu item hanya boleh memakai satu mata uang.
alter table public.item_catalog add column if not exists price_gems integer check (price_gems is null or price_gems > 0);
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'item_catalog_one_currency') then
    alter table public.item_catalog add constraint item_catalog_one_currency check (price_coins is null or price_gems is null);
  end if;
end $$;

-- 2. Harga baru dadu/frame/aura (sumber: assets/js/item-catalog.js TIER_PRICE)
-- BEGIN TIER PRICE SEED (dibuat oleh tools/wallet/gen-item-seed.js; jangan edit tangan)
update public.item_catalog c set price_coins = v.c, price_gems = v.g
from (values
  ('aura.amethyst', 15000, null),
  ('aura.celestial', null, 3000),
  ('aura.dragon', null, 1500),
  ('aura.electric', 5000, null),
  ('aura.emerald', 5000, null),
  ('aura.ender', 15000, null),
  ('aura.flame', 2000, null),
  ('aura.frost', 2000, null),
  ('aura.nature', 600, null),
  ('aura.nether', 15000, null),
  ('aura.ocean', 15000, null),
  ('aura.sculk', null, 500),
  ('aura.shadow', null, 500),
  ('aura.solar', null, 500),
  ('aura.stone', 600, null),
  ('dice.amethyst', 30000, null),
  ('dice.copper', 1500, null),
  ('dice.diamond', 30000, null),
  ('dice.dragon', null, 3000),
  ('dice.emas', 9000, null),
  ('dice.emerald', 30000, null),
  ('dice.ender', null, 1500),
  ('dice.frost', null, 600),
  ('dice.iron', 1500, null),
  ('dice.lapis', 9000, null),
  ('dice.magma', null, 600),
  ('dice.matrix', 30000, null),
  ('dice.netherite', null, 1500),
  ('dice.obsidian', 30000, null),
  ('dice.prismarine', null, 600),
  ('dice.quartz', null, 600),
  ('dice.redstone', 30000, null),
  ('dice.rumput', 500, null),
  ('dice.sculk', null, 1500),
  ('dice.stone', 500, null),
  ('dice.tnt', 1500, null),
  ('dice.void', null, 1500),
  ('dice.wood', 500, null),
  ('frame.amethyst', 12000, null),
  ('frame.celestial', null, 1500),
  ('frame.copper', 1500, null),
  ('frame.cosmic', null, 2000),
  ('frame.diamond', 9000, null),
  ('frame.dragon', null, 800),
  ('frame.ender', null, 450),
  ('frame.gold', 6000, null),
  ('frame.iron', 2500, null),
  ('frame.nether', 20000, null),
  ('frame.phoenix', null, 1100),
  ('frame.stone', 500, null),
  ('frame.storm', null, 600)
) as v(id, c, g)
where c.id = v.id;
-- END TIER PRICE SEED

-- 3. buy_item: mendukung harga emerald. Selain itu sama dengan 202611230001 (power-up tetap lewat buy_powerup).
create or replace function public.buy_item(p_item_id text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid  uuid := auth.uid();
  v_it   public.item_catalog;
  v_res  jsonb;
  v_have int;
  v_c    bigint;
  v_g    bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_it from public.item_catalog where id = p_item_id;
  if not found or v_it.starter or (v_it.price_coins is null and v_it.price_gems is null) or v_it.kind = 'powerup' then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;
  v_c := coalesce(v_it.price_coins, 0);
  v_g := coalesce(v_it.price_gems, 0);

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;   -- serialisasi: tidak ada beli ganda/balapan

  select qty into v_have from public.player_inventory where user_id = v_uid and item_id = p_item_id;
  if v_have is not null and not v_it.stackable then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dimiliki');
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

  insert into public.player_inventory(user_id, item_id) values (v_uid, p_item_id)
    on conflict (user_id, item_id) do update set qty = public.player_inventory.qty + 1;
  return jsonb_build_object('ok', true, 'item', p_item_id, 'spent', v_c, 'spent_gems', v_g,
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.buy_item(text) from public, anon;
grant execute on function public.buy_item(text) to authenticated;

-- buy_set (gear) memakai koin saja; gear tidak punya harga emerald, jadi tidak diubah.

-- 4. Tambang dibeli EMERALD. Naik tier makin mahal. Slot 1/2/3: buka 20 / 60 / 150.
--    Kecepatan Lv2..5 = 20 / 40 / 70 / 120, Peti Lv2..5 = 15 / 30 / 55 / 95, dikali 1,0 / 1,5 / 2,0 per slot. Boost tetap KOIN.
create or replace function public._mine_unlock_cost(p_slot int) returns bigint
language sql immutable as $$ select (array[20, 60, 150]::bigint[])[p_slot] $$;
create or replace function public._mine_up_cost(p_kind text, p_slot int, p_to int) returns bigint
language sql immutable as $$
  select round(
    case p_kind when 'speed' then (array[0, 20, 40, 70, 120]::numeric[])[p_to]
                when 'cap'   then (array[0, 15, 30, 55, 95]::numeric[])[p_to] end
    * (array[1.0, 1.5, 2.0]::numeric[])[p_slot])::bigint
$$;
-- Boost: lebih murah karena satu boost hanya menambah sedikit emerald (tetap koin).
create or replace function public._mine_boost_cost(p_slot int) returns bigint
language sql immutable as $$ select (array[150, 200, 300]::bigint[])[p_slot] $$;

create or replace function public.mine_unlock(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_cost bigint; v_gems bigint; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_slot is null or p_slot not between 1 and 3 then return jsonb_build_object('ok', false, 'reason', 'slot-tidak-valid'); end if;
  perform public._wallet_ensure(v_uid);
  select gems into v_gems from public.player_wallet where user_id = v_uid for update;   -- serialisasi semua aksi tambang akun ini
  if exists (select 1 from public.player_mines where user_id = v_uid and slot = p_slot) then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dibuka');
  end if;
  v_cost := public._mine_unlock_cost(p_slot);
  if v_gems < v_cost then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang', 'butuh', v_cost, 'gems', v_gems); end if;
  v_res := public._wallet_apply(v_uid, 0, -v_cost, 'mine_unlock', 'slot:' || p_slot);
  insert into public.player_mines(user_id, slot) values (v_uid, p_slot);
  return v_res || jsonb_build_object('slot_data', public._mine_slot_json(v_uid, p_slot));
end;
$$;
revoke all on function public.mine_unlock(int) from public, anon;
grant execute on function public.mine_unlock(int) to authenticated;

create or replace function public.mine_upgrade(p_slot int, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_mines; v_gems bigint; v_lv int; v_cost bigint; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_slot is null or p_slot not between 1 and 3 then return jsonb_build_object('ok', false, 'reason', 'slot-tidak-valid'); end if;
  if p_kind is null or p_kind not in ('speed', 'cap') then return jsonb_build_object('ok', false, 'reason', 'jenis-tidak-valid'); end if;
  perform public._wallet_ensure(v_uid);
  select gems into v_gems from public.player_wallet where user_id = v_uid for update;
  select * into r from public.player_mines where user_id = v_uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  v_lv := case p_kind when 'speed' then r.speed_lv else r.cap_lv end;
  if v_lv >= 5 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
  v_cost := public._mine_up_cost(p_kind, p_slot, v_lv + 1);
  if v_gems < v_cost then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang', 'butuh', v_cost, 'gems', v_gems); end if;
  v_res := public._wallet_apply(v_uid, 0, -v_cost, 'mine_upgrade', 'slot:' || p_slot || ':' || p_kind || ':' || (v_lv + 1));
  -- selesaikan produksi dengan laju LAMA sampai sekarang, baru ganti level
  update public.player_mines set
    stock = public._mine_stock_now(r), stock_at = now(),
    speed_lv = case when p_kind = 'speed' then v_lv + 1 else speed_lv end,
    cap_lv   = case when p_kind = 'cap'   then v_lv + 1 else cap_lv end
  where user_id = v_uid and slot = p_slot;
  return v_res || jsonb_build_object('slot_data', public._mine_slot_json(v_uid, p_slot));
end;
$$;
revoke all on function public.mine_upgrade(int, text) from public, anon;
grant execute on function public.mine_upgrade(int, text) to authenticated;

-- 5. Kurs tukar emerald -> koin seragam 50 koin per emerald (tutup arbitrase dengan harga item emerald).
create or replace function public.exchange_gems(p_pack int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c_gems  constant bigint[] := array[10, 40, 120];
  c_coins constant bigint[] := array[500, 2000, 6000];
  v_uid uuid := auth.uid(); v_n int; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_pack is null or p_pack < 0 or p_pack > 2 then return jsonb_build_object('ok', false, 'reason', 'paket-tidak-valid'); end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select count(*) + 1 into v_n from public.wallet_ledger where user_id = v_uid and reason = 'exchange';

  begin
    v_res := public._wallet_apply(v_uid, c_coins[p_pack + 1], -c_gems[p_pack + 1], 'exchange', 'ex#' || v_n);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_GEMS' then
      return jsonb_build_object('ok', false, 'reason', 'gem-kurang',
        'kurang', c_gems[p_pack + 1] - (select gems from public.player_wallet where user_id = v_uid));
    end if;
    raise;
  end;
  return jsonb_build_object('ok', true, 'pack', p_pack, 'spent_gems', c_gems[p_pack + 1], 'got_coins', c_coins[p_pack + 1],
                            'coins', (v_res ->> 'coins')::bigint, 'gems', (v_res ->> 'gems')::bigint);
end;
$$;
revoke all on function public.exchange_gems(int) from public, anon;
grant execute on function public.exchange_gems(int) to authenticated;

-- 6. Hadiah boss online: emerald diturunkan 10 -> 2 per menang (koin tetap 500, batas 10/hari).
create or replace function public.claim_boss_reward(p_room_id uuid) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_coins constant bigint := 500;   -- = Config.DRAGON_REWARD di klien
  c_gems  constant bigint := 2;
  c_daily constant int    := 10;    -- batas hadiah boss online per akun per hari WIB; menahan farming lewat room palsu
  v_uid    uuid := auth.uid();
  v_room   public.game_rooms;
  v_widx   int;
  v_winner text;
  v_n      int;
  v_res    jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
  select * into v_room from public.game_rooms where id = p_room_id;
  if v_room.status <> 'finished' then return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); end if;
  if not public._room_is_verified(p_room_id) then return jsonb_build_object('ok', false, 'reason', 'room_not_verified'); end if;
  v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                 then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
  v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
  if v_winner is null then return jsonb_build_object('ok', false, 'reason', 'no_result'); end if;
  if v_winner <> v_uid::text then return jsonb_build_object('ok', false, 'reason', 'not_winner'); end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select count(*) into v_n from public.wallet_ledger
    where user_id = v_uid and reason = 'boss' and created_at >= public._wib_day_start();
  if v_n >= c_daily then return jsonb_build_object('ok', false, 'reason', 'daily_cap'); end if;

  v_res := public._wallet_apply(v_uid, c_coins, c_gems, 'boss', p_room_id::text);
  return v_res || jsonb_build_object('reward_coins', c_coins, 'reward_gems', c_gems);
end;
$$;
revoke all on function public.claim_boss_reward(uuid) from public, anon;
grant execute on function public.claim_boss_reward(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611290001_pet_catalog.sql
-- ---------------------------------------------------------------------------
-- Pet: daftarkan 7 pet ke katalog SERVER (kind 'pet') + izinkan slot 'pet' pada tampilan aktif.
-- Terapkan SETELAH 202611130001_player_outfits.sql (butuh _item_equip_slot), 202611200001_aura_catalog.sql (versi _item_equip_slot sebelumnya)
-- dan 202611280001_economy_phase3_gems.sql (kolom price_gems + buy_item harga emerald). Aman diulang (upsert / create or replace).
-- Beli lewat buy_item (dompet server: koin T1-T4, emerald T5-T7), kepemilikan lewat inventory server, pilihan pet aktif tersimpan di
-- player_appearance.equipped['pet'] (ikut ke perangkat lain dan terlihat pemain lain lewat room_appearance_get) — jalur yang sama dengan aura.
-- Metadata & skill pet ada di supabase/pet_catalog.sql (tabel pet_catalog, hanya-baca); file ini hanya urusan jual-beli & equip.
-- Sumber kebenaran harga: assets/js/item-catalog.js (TIER_PRICE) -> tools/wallet/gen-item-seed.js (jalankan --check sebelum deploy).
-- BEGIN PET SEED (dibuat oleh tools/wallet/gen-item-seed.js; jangan edit tangan)
insert into public.item_catalog(id, kind, price_coins, price_gems, starter, stackable) values
  ('pet.arcane_owl', 'pet', 60000, null, false, false),
  ('pet.celestial_kitsune', 'pet', null, 6000, false, false),
  ('pet.copper_golem', 'pet', 9000, null, false, false),
  ('pet.crystal_axolotl', 'pet', 25000, null, false, false),
  ('pet.forest_pup', 'pet', 3000, null, false, false),
  ('pet.inferno_dragon', 'pet', null, 3000, false, false),
  ('pet.storm_wolf', 'pet', null, 1500, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, price_gems = excluded.price_gems, starter = excluded.starter, stackable = excluded.stackable;
-- END PET SEED

-- Slot equip per item: tambah kind 'pet' -> slot 'pet' (satu pet aktif, boleh kosong). Semua kind lama dipertahankan.
create or replace function public._item_equip_slot(p_id text) returns text
language sql stable security definer set search_path = public as $$
  select case c.kind
    when 'skin' then 'skin' when 'dice' then 'dice' when 'theme' then 'theme' when 'frame' then 'frame' when 'aura' then 'aura' when 'pet' then 'pet'
    when 'gear' then case when split_part(c.id, '.', 2) = 'acc' then 'g.acc.' || split_part(c.id, '.', 3) else 'g.' || split_part(c.id, '.', 2) end
  end
  from public.item_catalog c where c.id = p_id;
$$;
revoke all on function public._item_equip_slot(text) from public, anon, authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611300001_level_up_rewards.sql
-- ---------------------------------------------------------------------------
-- Hadiah naik level: koin tiap level + emerald (gems) di level kelipatan 5/10.
-- Server = otoritas. Klien hanya memanggil claim_level_rewards() setelah progres level tersinkron; nominal dihitung di sini.
--  * Tidak mengubah submit_match_result / fungsi XP yang ada (risiko rendah, mudah di-rollback).
--  * Idempoten: tiap level dibayar tepat sekali per akun (wallet_ledger unik per user+reason+ref_key, plus penanda player_level_reward).
--  * Lompat beberapa level sekaligus -> semua level yang terlewat dibayar dalam satu panggilan.
--  * Pemain lama TIDAK dibayar mundur: penanda diisi dengan level mereka saat migrasi ini jalan.
-- Rumus hadiah per level L (>= 2):  koin = 100 + 50*L (x2 bila L kelipatan 10);  gems = 25 bila L kelipatan 10, 10 bila kelipatan 5, selain itu 0.

create table if not exists public.player_level_reward (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  last_level int  not null default 1 check (last_level >= 1),
  updated_at timestamptz not null default now()
);
alter table public.player_level_reward enable row level security;
revoke all on public.player_level_reward from anon, authenticated;

-- Pemain lama: tandai level sekarang sebagai "sudah dibayar" (tanpa hadiah mundur).
insert into public.player_level_reward(user_id, last_level)
select user_id, level from public.player_stats
on conflict (user_id) do nothing;

-- Hadiah satu level (murni; tidak ada akses tabel).
create or replace function public._level_reward(p_level int, out coins bigint, out gems bigint)
language sql immutable as $$
  select ((100 + 50 * p_level) * case when p_level % 10 = 0 then 2 else 1 end)::bigint,
         (case when p_level % 10 = 0 then 25 when p_level % 5 = 0 then 10 else 0 end)::bigint;
$$;
revoke all on function public._level_reward(int) from public, anon, authenticated;

create or replace function public.claim_level_rewards() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid   uuid := auth.uid();
  v_cur   int;
  v_last  int;
  v_l     int;
  v_c     bigint;
  v_g     bigint;
  v_res   jsonb;
  v_tc    bigint := 0;
  v_tg    bigint := 0;
  v_lv    jsonb  := '[]'::jsonb;
  v_coins bigint;
  v_gems  bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  select level into v_cur from public.player_stats where user_id = v_uid;
  if v_cur is null then
    return jsonb_build_object('ok', true, 'levels', v_lv, 'reward_coins', 0, 'reward_gems', 0);
  end if;

  perform public._wallet_ensure(v_uid);
  insert into public.player_level_reward(user_id, last_level) values (v_uid, 1) on conflict (user_id) do nothing;
  select last_level into v_last from public.player_level_reward where user_id = v_uid for update;   -- serialisasi klaim paralel

  v_l := v_last + 1;
  while v_l <= v_cur loop
    select r.coins, r.gems into v_c, v_g from public._level_reward(v_l) r;
    v_res := public._wallet_apply(v_uid, v_c, v_g, 'level_up', v_l::text);
    if coalesce((v_res->>'duplicate')::boolean, false) = false then
      v_tc := v_tc + v_c; v_tg := v_tg + v_g;
      v_lv := v_lv || jsonb_build_array(jsonb_build_object('level', v_l, 'coins', v_c, 'gems', v_g));
    end if;
    v_l := v_l + 1;
  end loop;

  update public.player_level_reward set last_level = greatest(last_level, v_cur), updated_at = now() where user_id = v_uid;

  select coins, gems into v_coins, v_gems from public.player_wallet where user_id = v_uid;
  return jsonb_build_object('ok', true, 'levels', v_lv, 'reward_coins', v_tc, 'reward_gems', v_tg,
                            'wallet_coins', v_coins, 'wallet_gems', v_gems);
end;
$$;
revoke all on function public.claim_level_rewards() from public, anon;
grant execute on function public.claim_level_rewards() to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611310001_pvp_wins_unlock.sql
-- ---------------------------------------------------------------------------
-- PVP Clash: kemenangan duel -> membuka item terkunci (Ksatria Mahkota dst.).
-- Terapkan SETELAH 202611190004_server_derived_counters.sql (butuh player_counter_daily, player_stats) dan 202611130001+ (item_catalog, player_inventory).
--
-- Catatan keamanan: duel berjalan di klien, jadi server TIDAK bisa memverifikasi menang. Karena itu:
--   * record_pvp_win() hanya menaikkan counter dengan BATAS HARIAN (WIB), sama pola dengan peti (bump_player_counter);
--   * klien tidak mengirim jumlah/ID item; server membaca aturan buka dari tabel pvp_unlocks;
--   * item hanya masuk inventori lewat claim_pvp_unlock() setelah pvp_wins server >= min_wins.
-- Membuka dengan curang tetap butuh (min_wins / batas harian) hari berbeda; ubah c_cap_daily bila perlu.

alter table public.player_stats add column if not exists pvp_wins int not null default 0 check (pvp_wins >= 0);

-- Katalog server: skin.ksatria (tidak dijual; didapat lewat PVP).
insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('skin.ksatria', 'skin', null, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;

-- Aturan buka: item_id -> jumlah kemenangan PVP minimal. Tabel tertutup (hanya lewat RPC).
create table if not exists public.pvp_unlocks (
  item_id  text primary key references public.item_catalog(id),
  min_wins int  not null check (min_wins > 0)
);
alter table public.pvp_unlocks enable row level security;
revoke all on public.pvp_unlocks from anon, authenticated;

insert into public.pvp_unlocks(item_id, min_wins) values
  ('skin.ksatria', 10)
on conflict (item_id) do update set min_wins = excluded.min_wins;

-- ============ record_pvp_win: +1 kemenangan, batas harian ============
create or replace function public.record_pvp_win()
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_cap_daily constant int := 20;   -- kemenangan PVP yang dihitung per hari WIB
  v_uid  uuid := auth.uid();
  v_day  date := (now() at time zone 'Asia/Jakarta')::date;
  v_used int;
  v_val  int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  insert into public.player_counter_daily(user_id, day, kind) values (v_uid, v_day, 'pvp_wins') on conflict do nothing;
  select total into v_used from public.player_counter_daily
    where user_id = v_uid and day = v_day and kind = 'pvp_wins' for update;   -- serialisasi: batas tidak bisa dilompati paralel

  if v_used >= c_cap_daily then
    select pvp_wins into v_val from public.player_stats where user_id = v_uid;
    return jsonb_build_object('ok', false, 'reason', 'daily_cap', 'cap', c_cap_daily, 'value', v_val);
  end if;

  update public.player_counter_daily set total = total + 1 where user_id = v_uid and day = v_day and kind = 'pvp_wins';
  update public.player_stats set pvp_wins = pvp_wins + 1, updated_at = now() where user_id = v_uid;
  select pvp_wins into v_val from public.player_stats where user_id = v_uid;
  return jsonb_build_object('ok', true, 'value', v_val, 'cap', c_cap_daily);
end;
$$;
revoke all on function public.record_pvp_win() from public, anon;
grant execute on function public.record_pvp_win() to authenticated;

-- ============ claim_pvp_unlock: klaim item yang syaratnya sudah terpenuhi ============
-- Hasil ok     : {ok:true, item, wins}  (sudah dimiliki -> ok dengan already:true, tanpa menulis)
-- Hasil gagal  : tidak-tersedia (ID tak ada di pvp_unlocks) | belum-cukup (dengan wins & min_wins)
create or replace function public.claim_pvp_unlock(p_item_id text)
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  v_uid  uuid := auth.uid();
  v_min  int;
  v_wins int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_item_id is null then return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia'); end if;

  select min_wins into v_min from public.pvp_unlocks where item_id = p_item_id;
  if v_min is null then return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia'); end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  select pvp_wins into v_wins from public.player_stats where user_id = v_uid for update;
  if v_wins < v_min then
    return jsonb_build_object('ok', false, 'reason', 'belum-cukup', 'wins', v_wins, 'min_wins', v_min);
  end if;

  if exists (select 1 from public.player_inventory where user_id = v_uid and item_id = p_item_id) then
    return jsonb_build_object('ok', true, 'already', true, 'item', p_item_id, 'wins', v_wins);
  end if;
  insert into public.player_inventory(user_id, item_id) values (v_uid, p_item_id) on conflict do nothing;
  return jsonb_build_object('ok', true, 'item', p_item_id, 'wins', v_wins);
end;
$$;
revoke all on function public.claim_pvp_unlock(text) from public, anon;
grant execute on function public.claim_pvp_unlock(text) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611320001_match_coin_reward.sql
-- ---------------------------------------------------------------------------
-- Koin hadiah per pertandingan (menang DAN kalah), dibayar server di submit_match_result.
-- Sebelumnya match hanya memberi XP + poin; koin hanya dari boss/level/misi.
--   * Online terverifikasi: menang +40, kalah +15 koin. Lawan CPU / room tak terverifikasi: menang +10, kalah +5.
--   * Batas 300 koin/hari WIB dari match (ledger reason 'match'); jeda 45 detik antar match tetap berlaku.
--   * Hasil dikembalikan di 'reward_coins' (klien hanya menampilkan). Ubah angka lewat konstanta c_coin_* di bawah.
-- Terapkan SETELAH 202611190003 dan migrasi wallet (butuh _wallet_apply/_wallet_ensure/_wib_day_start).

create or replace function public.submit_match_result(
  p_match_id text,
  p_won boolean,
  p_name text,
  p_xp_total bigint default 0,
  p_room_id uuid default null,
  p_mode text default null,
  p_players int default null,
  p_stats jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  c_xp_win  constant int := 120;   -- match online terverifikasi
  c_xp_loss constant int := 40;
  c_xp_win_cpu  constant int := 30;   -- lawan CPU / room tak terverifikasi: XP kecil
  c_xp_loss_cpu constant int := 10;
  c_pts_win constant int := 100;
  c_pts_loss constant int := 10;
  c_coin_win       constant bigint := 40;   -- koin match online terverifikasi (menang)
  c_coin_loss      constant bigint := 15;   -- koin match online terverifikasi (kalah) - kalah tetap dapat koin
  c_coin_win_cpu   constant bigint := 10;   -- lawan CPU / room tak terverifikasi
  c_coin_loss_cpu  constant bigint := 5;
  c_coin_daily_cap constant bigint := 300;  -- batas total koin dari match per akun per hari WIB (anti-farming)
  v_uid    uuid := auth.uid();
  v_name   text := left(btrim(coalesce(p_name, '')), 24);
  v_wk     date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_rows   integer;
  v_s      public.player_stats;
  v_room   public.game_rooms;
  v_online boolean := false;
  v_won    boolean := coalesce(p_won, false);
  v_key    text := p_match_id;
  v_widx   int;
  v_winner text;
  v_pts    int;
  v_gain   int;
  v_xp     bigint;
  v_coins  bigint := 0;
  v_today  bigint;
  v_dice  int := public._clamp_json_int(p_stats, 'dice', 300);
  v_lad   int := public._clamp_json_int(p_stats, 'ladders', 60);
  v_snk   int := public._clamp_json_int(p_stats, 'snakes', 60);
  v_skl   int := public._clamp_json_int(p_stats, 'skills', 100);
  v_drg   int := public._clamp_json_int(p_stats, 'dragon_hits', 100);
  v_ids   text[] := '{}';
  v_swins text[];
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_match_id is null or char_length(p_match_id) not between 1 and 80 then raise exception 'BAD_MATCH_ID'; end if;
  if v_name = '' then v_name := 'Player'; end if;

  if p_room_id is not null then
    if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
    select * into v_room from public.game_rooms where id = p_room_id;
    if v_room.status <> 'finished' then
      return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); -- klien boleh mencoba lagi sebentar lagi
    end if;
    v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                   then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
    v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
    if v_winner is null then
      return jsonb_build_object('ok', false, 'reason', 'no_result');
    end if;
    if public._room_is_verified(p_room_id) then
      v_online := true;
      v_won := (v_winner = v_uid::text);   -- klaim klien (p_won) diabaikan
    end if;                                 -- room tak terverifikasi: diperlakukan seperti lawan CPU (XP kecil, tanpa poin leaderboard)
  end if;

  v_gain := case when v_online then (case when v_won then c_xp_win else c_xp_loss end)
                 else (case when v_won then c_xp_win_cpu else c_xp_loss_cpu end) end;
  v_pts  := case when not v_online then 0 when v_won then c_pts_win else c_pts_loss end;

  insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  if v_s.last_match_at is not null and v_s.last_match_at > now() - interval '45 seconds' then
    return jsonb_build_object('ok', true, 'ignored', 'too_fast');
  end if;

  if v_online then
    perform 1 from public.player_room_credits
      where user_id = v_uid and room_id = p_room_id and credited_at > now() - interval '3 minutes';
    if found then return jsonb_build_object('ok', true, 'duplicate', true); end if;
    insert into public.player_room_credits(user_id, room_id, credited_at) values (v_uid, p_room_id, now())
      on conflict (user_id, room_id) do update set credited_at = excluded.credited_at;
    v_key := left('room:' || p_room_id::text || ':' || to_char(now() at time zone 'utc', 'YYYYMMDDHH24MISS'), 80);
  end if;

  insert into public.player_match_results(user_id, match_id) values (v_uid, v_key) on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

  if v_s.week_key <> v_wk then v_s.week_key := v_wk; v_s.week_points := 0; end if;
  v_xp := least(v_s.xp + v_gain, 1000000);   -- XP dari server, bukan dari klien

  v_swins := v_s.skill_wins;
  if v_won and p_stats is not null and jsonb_typeof(p_stats -> 'skill_ids') = 'array' then
    select coalesce(array_agg(left(x, 30)), '{}') into v_ids
    from (select jsonb_array_elements_text(p_stats -> 'skill_ids') as x limit 8) q
    where btrim(x) <> '';
    select coalesce(array_agg(x order by x), '{}') into v_swins
    from (select distinct x from unnest(v_s.skill_wins || v_ids) as x limit 40) q;
  end if;

  update public.player_stats set
    name          = v_name,
    xp            = v_xp,
    level         = public.level_from_xp(v_xp),
    plays         = v_s.plays + 1,
    wins          = v_s.wins + (case when v_won then 1 else 0 end),
    streak        = case when v_won then v_s.streak + 1 else 0 end,
    best_streak   = greatest(v_s.best_streak, case when v_won then v_s.streak + 1 else 0 end),
    points        = v_s.points + v_pts,
    week_key      = v_s.week_key,
    week_points   = v_s.week_points + v_pts,
    dice_rolls    = v_s.dice_rolls + v_dice,
    ladders       = v_s.ladders + v_lad,
    snakes        = v_s.snakes + v_snk,
    skills_used   = v_s.skills_used + v_skl,
    dragon_hits   = v_s.dragon_hits + v_drg,
    skill_wins    = v_swins,
    last_match_at = now(),
    updated_at    = now()
  where user_id = v_uid;

  insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
  values (v_uid, v_key, v_won, case when v_online then 'online' else 'cpu' end,
          case when p_players between 1 and 8 then p_players end,
          (v_xp - v_s.xp)::int, v_pts,
          jsonb_build_object('dice', v_dice, 'ladders', v_lad, 'snakes', v_snk, 'skills', v_skl, 'dragon_hits', v_drg))
  on conflict do nothing;

  delete from public.player_match_history h
  where h.user_id = v_uid
    and h.id not in (select id from public.player_match_history
                     where user_id = v_uid order by created_at desc, id desc limit 50);

  -- Koin match: menang ATAU kalah dapat koin (kalah lebih kecil). Server menentukan nominal; ref_key = id match -> tidak bisa dobel.
  v_coins := case when v_online then (case when v_won then c_coin_win else c_coin_loss end)
                  else (case when v_won then c_coin_win_cpu else c_coin_loss_cpu end) end;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select coalesce(sum(delta_coins), 0) into v_today from public.wallet_ledger
    where user_id = v_uid and reason = 'match' and created_at >= public._wib_day_start();
  v_coins := greatest(least(v_coins, c_coin_daily_cap - v_today), 0);
  if v_coins > 0 then perform public._wallet_apply(v_uid, v_coins, 0, 'match', v_key); end if;

  return jsonb_build_object('ok', true, 'duplicate', false, 'won', v_won, 'online', v_online,
                            'points', v_pts, 'xp_gain', (v_xp - v_s.xp)::int, 'reward_coins', v_coins);
end;
$$;
revoke all on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) from public, anon;
grant execute on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611330001_chest_system.sql
-- ---------------------------------------------------------------------------
-- Sistem Chest harian. Idempotent (create or replace / if not exists).
--   1. Chest harian: Kayu (main 1 game), Silver (3 game), Gold (10 game); tiap jenis maksimal 1x per hari WIB.
--      Jumlah game hari ini dihitung SERVER dari player_match_history (hari WIB) -> klien tidak melaporkan apa pun.
--   2. Penyimpanan: maksimal 10 chest. Maksimal 3 chest diproses (timer) bersamaan; sisanya antre di penyimpanan.
--   3. Membuka chest butuh waktu tunggu (Kayu 10 mnt, Silver 1 jam, Gold 4 jam). Boleh dipercepat dengan gem
--      (biaya = 1 gem per 30 menit tersisa, minimal 1).
--   4. Hadiah (koin/gem/XP) diundi di server saat chest diambil. Kunci idempoten dompet = 'chest' + id chest.
--   5. Setiap chest yang diambil menambah player_stats.chests (misi harian "Buka Peti" + achievement Peti).
-- Nominal dan waktu HANYA di _chest_defs / _chest_roll / _chest_skip_cost di bawah. Power belum jadi hadiah (tahap lanjut).

-- ============ 1. Tabel ============
create table if not exists public.player_chest_daily (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  day        date not null,
  claimed    text[] not null default '{}',
  updated_at timestamptz not null default now()
);
alter table public.player_chest_daily enable row level security;
revoke all on public.player_chest_daily from anon, authenticated;

create table if not exists public.player_chest (
  id              bigserial primary key,
  user_id         uuid not null references auth.users(id) on delete cascade,
  kind            text not null check (kind in ('wood', 'silver', 'gold')),
  source          text not null default 'daily',
  status          text not null default 'stored' check (status in ('stored', 'opening', 'collected')),
  created_at      timestamptz not null default now(),
  open_started_at timestamptz,
  open_ready_at   timestamptz,
  collected_at    timestamptz
);
create index if not exists player_chest_user_idx on public.player_chest (user_id, status);
alter table public.player_chest enable row level security;
revoke all on public.player_chest from anon, authenticated;
revoke all on sequence public.player_chest_id_seq from anon, authenticated;

-- ============ 2. Definisi (urutan tampil) ============
create or replace function public._chest_defs() returns table(ord int, kind text, need_plays int, open_secs int)
language sql immutable as $$
  select * from (values
    (1, 'wood',   1,   600),
    (2, 'silver', 3,  3600),
    (3, 'gold',  10, 14400)
  ) v(ord, kind, need_plays, open_secs)
$$;
revoke all on function public._chest_defs() from public, anon, authenticated;

-- Biaya gem untuk melewati sisa waktu: 1 gem per 30 menit (dibulatkan ke atas), minimal 1.
create or replace function public._chest_skip_cost(p_secs int) returns int
language sql immutable as $$
  select case when coalesce(p_secs, 0) <= 0 then 0 else greatest(1, ceil(p_secs / 1800.0)::int) end
$$;
revoke all on function public._chest_skip_cost(int) from public, anon, authenticated;

-- Undi hadiah. Kayu 50-100 koin | Silver 150-250 koin, 10% +1 gem | Gold 350-500 koin + 1 gem. XP 10/25/60.
create or replace function public._chest_roll(p_kind text) returns jsonb
language plpgsql volatile as $$
declare v_c int; v_g int := 0; v_x int;
begin
  if p_kind = 'wood' then
    v_c := 50 + floor(random() * 51)::int;  v_x := 10;
  elsif p_kind = 'silver' then
    v_c := 150 + floor(random() * 101)::int; v_x := 25;
    if random() < 0.10 then v_g := 1; end if;
  elsif p_kind = 'gold' then
    v_c := 350 + floor(random() * 151)::int; v_x := 60; v_g := 1;
  else
    raise exception 'BAD_CHEST_KIND';
  end if;
  return jsonb_build_object('coins', v_c, 'gems', v_g, 'xp', v_x);
end;
$$;
revoke all on function public._chest_roll(text) from public, anon, authenticated;

-- ============ 3. Helper ============
-- Jumlah game yang tercatat hari ini (WIB).
create or replace function public._chest_plays_today(p_user uuid) returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.player_match_history h
   where h.user_id = p_user
     and h.created_at >= (public._wib_today()::timestamp at time zone 'Asia/Jakarta')
$$;
revoke all on function public._chest_plays_today(uuid) from public, anon, authenticated;

-- Pastikan baris harian ada dan reset klaim bila hari WIB berganti; kunci baris.
create or replace function public._chest_roll_day(p_user uuid) returns public.player_chest_daily
language plpgsql security definer set search_path = public as $$
declare v_d public.player_chest_daily; v_today date := public._wib_today();
begin
  insert into public.player_chest_daily(user_id, day) values (p_user, v_today) on conflict (user_id) do nothing;
  update public.player_chest_daily set day = v_today, claimed = '{}', updated_at = now()
   where user_id = p_user and day <> v_today;
  select * into v_d from public.player_chest_daily where user_id = p_user for update;
  return v_d;
end;
$$;
revoke all on function public._chest_roll_day(uuid) from public, anon, authenticated;

-- Status lengkap untuk klien (read-only; baris harian sudah di-roll oleh pemanggil).
create or replace function public._chest_json(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_d public.player_chest_daily; v_plays int := public._chest_plays_today(p_user);
  v_daily jsonb; v_list jsonb; v_cnt int; v_open int;
begin
  select * into v_d from public.player_chest_daily where user_id = p_user;

  select jsonb_agg(jsonb_build_object(
           'kind', d.kind, 'need', d.need_plays, 'progress', least(d.need_plays, v_plays),
           'status', case when d.kind = any(coalesce(v_d.claimed, '{}')) then 'claimed'
                          when v_plays >= d.need_plays then 'ready' else 'todo' end) order by d.ord)
    into v_daily from public._chest_defs() d;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'kind', c.kind,
           'status', case when c.status = 'opening' and c.open_ready_at <= now() then 'ready' else c.status end,
           'open_secs', d.open_secs,
           'seconds_left', case when c.status = 'opening' then greatest(0, ceil(extract(epoch from (c.open_ready_at - now())))::int) else d.open_secs end,
           'skip_cost', case when c.status = 'opening'
                             then public._chest_skip_cost(greatest(0, ceil(extract(epoch from (c.open_ready_at - now())))::int)) else 0 end
         ) order by c.id), '[]'::jsonb)
    into v_list
    from public.player_chest c join public._chest_defs() d on d.kind = c.kind
   where c.user_id = p_user and c.status <> 'collected';

  select count(*)::int, count(*) filter (where status = 'opening')::int
    into v_cnt, v_open from public.player_chest where user_id = p_user and status <> 'collected';

  return jsonb_build_object('day', coalesce(v_d.day, public._wib_today()), 'seconds_to_reset', public._secs_to_wib_reset(),
    'plays_today', v_plays, 'daily', v_daily,
    'all_claimed', coalesce((select bool_and(d.kind = any(coalesce(v_d.claimed, '{}'))) from public._chest_defs() d), false),
    'max_storage', 10, 'max_open', 3, 'count', v_cnt, 'opening', v_open, 'chests', v_list);
end;
$$;
revoke all on function public._chest_json(uuid) from public, anon, authenticated;

-- ============ 4. RPC untuk klien ============
create or replace function public.chest_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  perform public._chest_roll_day(v_uid);
  return jsonb_build_object('ok', true) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_get() from public, anon;
grant execute on function public.chest_get() to authenticated;

-- Klaim chest harian -> masuk penyimpanan.
create or replace function public.chest_claim_daily(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_d public.player_chest_daily; v_def record; v_cnt int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_def from public._chest_defs() where kind = p_kind;
  if not found then raise exception 'BAD_CHEST_KIND'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  v_d := public._chest_roll_day(v_uid);

  if p_kind = any(v_d.claimed) then return jsonb_build_object('ok', false, 'reason', 'sudah-klaim'); end if;
  if public._chest_plays_today(v_uid) < v_def.need_plays then return jsonb_build_object('ok', false, 'reason', 'belum-selesai'); end if;
  select count(*)::int into v_cnt from public.player_chest where user_id = v_uid and status <> 'collected';
  if v_cnt >= 10 then return jsonb_build_object('ok', false, 'reason', 'penuh'); end if;

  insert into public.player_chest(user_id, kind, source) values (v_uid, p_kind, 'daily');
  update public.player_chest_daily set claimed = array_append(claimed, p_kind), updated_at = now() where user_id = v_uid;
  return jsonb_build_object('ok', true, 'kind', p_kind) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_claim_daily(text) from public, anon;
grant execute on function public.chest_claim_daily(text) to authenticated;

-- Mulai membuka chest (timer jalan). Maksimal 3 chest diproses bersamaan.
create or replace function public.chest_start(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_c public.player_chest; v_def record; v_open int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select * into v_c from public.player_chest where id = p_id and user_id = v_uid for update;
  if not found or v_c.status = 'collected' then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  if v_c.status = 'opening' then return jsonb_build_object('ok', false, 'reason', 'sudah-dibuka'); end if;
  select count(*)::int into v_open from public.player_chest where user_id = v_uid and status = 'opening';
  if v_open >= 3 then return jsonb_build_object('ok', false, 'reason', 'slot-penuh'); end if;

  select * into v_def from public._chest_defs() where kind = v_c.kind;
  update public.player_chest
     set status = 'opening', open_started_at = now(), open_ready_at = now() + make_interval(secs => v_def.open_secs)
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_start(bigint) from public, anon;
grant execute on function public.chest_start(bigint) to authenticated;

-- Percepat sisa waktu dengan gem.
create or replace function public.chest_open_now(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_c public.player_chest; v_secs int; v_cost int; v_w jsonb; v_gems bigint;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select * into v_c from public.player_chest where id = p_id and user_id = v_uid for update;
  if not found or v_c.status = 'collected' then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  if v_c.status <> 'opening' then return jsonb_build_object('ok', false, 'reason', 'belum-dibuka'); end if;

  v_secs := greatest(0, ceil(extract(epoch from (v_c.open_ready_at - now())))::int);
  if v_secs = 0 then return jsonb_build_object('ok', true, 'cost', 0) || public._chest_json(v_uid); end if;
  v_cost := public._chest_skip_cost(v_secs);

  select gems into v_gems from public.player_wallet where user_id = v_uid;
  if v_gems < v_cost then return jsonb_build_object('ok', false, 'reason', 'gem-kurang', 'cost', v_cost); end if;

  v_w := public._wallet_apply(v_uid, 0, -v_cost, 'chest_skip', 'skip:' || p_id);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-dibayar'); end if;
  update public.player_chest set open_ready_at = now() where id = p_id;
  return jsonb_build_object('ok', true, 'cost', v_cost,
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_open_now(bigint) from public, anon;
grant execute on function public.chest_open_now(bigint) to authenticated;

-- Ambil hadiah chest yang timernya sudah selesai. Hadiah diundi di sini.
create or replace function public.chest_collect(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_c public.player_chest; v_rw jsonb; v_w jsonb; v_xp int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select * into v_c from public.player_chest where id = p_id and user_id = v_uid for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  if v_c.status = 'collected' then return jsonb_build_object('ok', false, 'reason', 'sudah-diambil'); end if;
  if v_c.status <> 'opening' then return jsonb_build_object('ok', false, 'reason', 'belum-dibuka'); end if;
  if v_c.open_ready_at > now() then return jsonb_build_object('ok', false, 'reason', 'belum-siap'); end if;

  v_rw := public._chest_roll(v_c.kind);
  v_xp := (v_rw ->> 'xp')::int;
  v_w := public._wallet_apply(v_uid, (v_rw ->> 'coins')::bigint, (v_rw ->> 'gems')::bigint, 'chest', 'collect:' || p_id);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-diambil'); end if;

  update public.player_chest set status = 'collected', collected_at = now() where id = p_id;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats
     set chests = chests + 1, xp = xp + v_xp, level = public.level_from_xp(xp + v_xp), updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'id', p_id, 'kind', v_c.kind,
           'coins', (v_rw ->> 'coins')::int, 'gems', (v_rw ->> 'gems')::int, 'xp', v_xp,
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_collect(bigint) from public, anon;
grant execute on function public.chest_collect(bigint) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611340001_match_ingame_bonus.sql
-- ---------------------------------------------------------------------------
-- Koin & XP IN-GAME (Chest board + hiburan tiga-6) dibayar server di akhir match, di atas hadiah dasar menang/kalah.
--   * Klien hanya melaporkan jumlah di p_stats ('ingame_coins', 'ingame_xp'); server MEMBATASI per match:
--       online terverifikasi: maks 60 koin & 60 XP | lawan CPU / room tak terverifikasi: maks 30 koin & 30 XP.
--   * Koin in-game ikut batas harian 300 koin dari match (anti-farming): koin dasar dibayar dulu, sisa kuota untuk koin in-game.
--   * Hasil dikembalikan terpisah: 'reward_coins' (dasar), 'ingame_coins', 'ingame_xp' (sudah termasuk di 'xp_gain') -> klien menampilkan
--     hadiah dasar dulu, lalu in-game menyusul dengan animasi hitung. Power dari Chest hanya berlaku di match itu (tidak lewat server).
-- Menggantikan submit_match_result dari 202611320001 (isi sama + bagian in-game). Ubah angka lewat konstanta c_ingame_* di bawah.

create or replace function public.submit_match_result(
  p_match_id text,
  p_won boolean,
  p_name text,
  p_xp_total bigint default 0,
  p_room_id uuid default null,
  p_mode text default null,
  p_players int default null,
  p_stats jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  c_xp_win  constant int := 120;   -- match online terverifikasi
  c_xp_loss constant int := 40;
  c_xp_win_cpu  constant int := 30;   -- lawan CPU / room tak terverifikasi: XP kecil
  c_xp_loss_cpu constant int := 10;
  c_pts_win constant int := 100;
  c_pts_loss constant int := 10;
  c_coin_win       constant bigint := 40;   -- koin match online terverifikasi (menang)
  c_coin_loss      constant bigint := 15;   -- koin match online terverifikasi (kalah) - kalah tetap dapat koin
  c_coin_win_cpu   constant bigint := 10;   -- lawan CPU / room tak terverifikasi
  c_coin_loss_cpu  constant bigint := 5;
  c_coin_daily_cap constant bigint := 300;  -- batas total koin dari match per akun per hari WIB (anti-farming)
  c_ingame_coin_online constant int := 60;  -- batas koin in-game per match (online terverifikasi)
  c_ingame_xp_online   constant int := 60;
  c_ingame_coin_cpu    constant int := 30;  -- lawan CPU / room tak terverifikasi
  c_ingame_xp_cpu      constant int := 30;
  v_uid    uuid := auth.uid();
  v_name   text := left(btrim(coalesce(p_name, '')), 24);
  v_wk     date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_rows   integer;
  v_s      public.player_stats;
  v_room   public.game_rooms;
  v_online boolean := false;
  v_won    boolean := coalesce(p_won, false);
  v_key    text := p_match_id;
  v_widx   int;
  v_winner text;
  v_pts    int;
  v_gain   int;
  v_xp     bigint;
  v_coins  bigint := 0;
  v_ig_coin bigint := 0;
  v_ig_xp  int := 0;
  v_today  bigint;
  v_dice  int := public._clamp_json_int(p_stats, 'dice', 300);
  v_lad   int := public._clamp_json_int(p_stats, 'ladders', 60);
  v_snk   int := public._clamp_json_int(p_stats, 'snakes', 60);
  v_skl   int := public._clamp_json_int(p_stats, 'skills', 100);
  v_drg   int := public._clamp_json_int(p_stats, 'dragon_hits', 100);
  v_ids   text[] := '{}';
  v_swins text[];
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_match_id is null or char_length(p_match_id) not between 1 and 80 then raise exception 'BAD_MATCH_ID'; end if;
  if v_name = '' then v_name := 'Player'; end if;

  if p_room_id is not null then
    if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
    select * into v_room from public.game_rooms where id = p_room_id;
    if v_room.status <> 'finished' then
      return jsonb_build_object('ok', false, 'reason', 'room_not_finished'); -- klien boleh mencoba lagi sebentar lagi
    end if;
    v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                   then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
    v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
    if v_winner is null then
      return jsonb_build_object('ok', false, 'reason', 'no_result');
    end if;
    if public._room_is_verified(p_room_id) then
      v_online := true;
      v_won := (v_winner = v_uid::text);   -- klaim klien (p_won) diabaikan
    end if;                                 -- room tak terverifikasi: diperlakukan seperti lawan CPU (XP kecil, tanpa poin leaderboard)
  end if;

  v_ig_coin := public._clamp_json_int(p_stats, 'ingame_coins', case when v_online then c_ingame_coin_online else c_ingame_coin_cpu end);
  v_ig_xp   := public._clamp_json_int(p_stats, 'ingame_xp',    case when v_online then c_ingame_xp_online   else c_ingame_xp_cpu   end);

  v_gain := case when v_online then (case when v_won then c_xp_win else c_xp_loss end)
                 else (case when v_won then c_xp_win_cpu else c_xp_loss_cpu end) end;
  v_gain := v_gain + v_ig_xp;   -- XP in-game (dibatasi di atas)
  v_pts  := case when not v_online then 0 when v_won then c_pts_win else c_pts_loss end;

  insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  if v_s.last_match_at is not null and v_s.last_match_at > now() - interval '45 seconds' then
    return jsonb_build_object('ok', true, 'ignored', 'too_fast');
  end if;

  if v_online then
    perform 1 from public.player_room_credits
      where user_id = v_uid and room_id = p_room_id and credited_at > now() - interval '3 minutes';
    if found then return jsonb_build_object('ok', true, 'duplicate', true); end if;
    insert into public.player_room_credits(user_id, room_id, credited_at) values (v_uid, p_room_id, now())
      on conflict (user_id, room_id) do update set credited_at = excluded.credited_at;
    v_key := left('room:' || p_room_id::text || ':' || to_char(now() at time zone 'utc', 'YYYYMMDDHH24MISS'), 80);
  end if;

  insert into public.player_match_results(user_id, match_id) values (v_uid, v_key) on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

  if v_s.week_key <> v_wk then v_s.week_key := v_wk; v_s.week_points := 0; end if;
  v_xp := least(v_s.xp + v_gain, 1000000);   -- XP dari server, bukan dari klien

  v_swins := v_s.skill_wins;
  if v_won and p_stats is not null and jsonb_typeof(p_stats -> 'skill_ids') = 'array' then
    select coalesce(array_agg(left(x, 30)), '{}') into v_ids
    from (select jsonb_array_elements_text(p_stats -> 'skill_ids') as x limit 8) q
    where btrim(x) <> '';
    select coalesce(array_agg(x order by x), '{}') into v_swins
    from (select distinct x from unnest(v_s.skill_wins || v_ids) as x limit 40) q;
  end if;

  update public.player_stats set
    name          = v_name,
    xp            = v_xp,
    level         = public.level_from_xp(v_xp),
    plays         = v_s.plays + 1,
    wins          = v_s.wins + (case when v_won then 1 else 0 end),
    streak        = case when v_won then v_s.streak + 1 else 0 end,
    best_streak   = greatest(v_s.best_streak, case when v_won then v_s.streak + 1 else 0 end),
    points        = v_s.points + v_pts,
    week_key      = v_s.week_key,
    week_points   = v_s.week_points + v_pts,
    dice_rolls    = v_s.dice_rolls + v_dice,
    ladders       = v_s.ladders + v_lad,
    snakes        = v_s.snakes + v_snk,
    skills_used   = v_s.skills_used + v_skl,
    dragon_hits   = v_s.dragon_hits + v_drg,
    skill_wins    = v_swins,
    last_match_at = now(),
    updated_at    = now()
  where user_id = v_uid;

  insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
  values (v_uid, v_key, v_won, case when v_online then 'online' else 'cpu' end,
          case when p_players between 1 and 8 then p_players end,
          (v_xp - v_s.xp)::int, v_pts,
          jsonb_build_object('dice', v_dice, 'ladders', v_lad, 'snakes', v_snk, 'skills', v_skl, 'dragon_hits', v_drg,
                             'ingame_coins', v_ig_coin, 'ingame_xp', v_ig_xp))
  on conflict do nothing;

  delete from public.player_match_history h
  where h.user_id = v_uid
    and h.id not in (select id from public.player_match_history
                     where user_id = v_uid order by created_at desc, id desc limit 50);

  -- Koin match: menang ATAU kalah dapat koin (kalah lebih kecil). Server menentukan nominal; ref_key = id match -> tidak bisa dobel.
  v_coins := case when v_online then (case when v_won then c_coin_win else c_coin_loss end)
                  else (case when v_won then c_coin_win_cpu else c_coin_loss_cpu end) end;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select coalesce(sum(delta_coins), 0) into v_today from public.wallet_ledger
    where user_id = v_uid and reason = 'match' and created_at >= public._wib_day_start();
  v_coins := greatest(least(v_coins, c_coin_daily_cap - v_today), 0);
  v_ig_coin := greatest(least(v_ig_coin, c_coin_daily_cap - v_today - v_coins), 0);   -- koin in-game memakai sisa kuota harian
  if v_coins + v_ig_coin > 0 then perform public._wallet_apply(v_uid, v_coins + v_ig_coin, 0, 'match', v_key); end if;

  return jsonb_build_object('ok', true, 'duplicate', false, 'won', v_won, 'online', v_online,
                            'points', v_pts, 'xp_gain', (v_xp - v_s.xp)::int, 'reward_coins', v_coins,
                            'ingame_coins', v_ig_coin, 'ingame_xp', least(v_ig_xp, (v_xp - v_s.xp)::int));
end;
$$;
revoke all on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) from public, anon;
grant execute on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611350001_pvp_knight_gear.sql
-- ---------------------------------------------------------------------------
-- Set PVP: Ksatria Mahkota & Ksatria Rival (wajah, rambut, baju, celana, sepatu, mahkota, zirah, bahu, jubah, pedang).
-- Terapkan SETELAH 202611310001_pvp_wins_unlock.sql (butuh pvp_unlocks, player_stats.pvp_wins) dan 202611130001_player_outfits.sql.
-- Aman diulang (upsert / create or replace).
--
--   * 20 item gear baru di item_catalog: tidak dijual (price_coins null), bukan starter. Dibuka HANYA lewat claim_pvp_unlocks
--     setelah pvp_wins server >= min_wins (record_pvp_win sudah dibatasi harian). Klien tidak mengirim syarat/jumlah.
--   * claim_pvp_unlocks(p_item_ids): klaim banyak item sekaligus (satu set) dalam SATU transaksi; item yang syaratnya belum
--     terpenuhi dilaporkan di 'locked' (dengan min_wins), yang sudah dimiliki di 'already'.
--   * _appearance_normalize: wajah (eyes) & rambut (hair) yang ADA di katalog kini wajib dimiliki. Sebelumnya hanya dicek bentuk
--     datanya, sehingga id wajah terkunci bisa disimpan lewat appearance_save tanpa memiliki. Mata/rambut dasar (tidak ada di katalog)
--     tetap gratis.
--   * Angka min_wins di sini harus sama dengan unlock.wins di assets/js/item-catalog.js (PVP_SETS); itu hanya info tampilan.

insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('gear.boots.mahkota', 'gear', null, false, false),
  ('gear.boots.rival', 'gear', null, false, false),
  ('gear.cape.mahkota', 'gear', null, false, false),
  ('gear.cape.rival', 'gear', null, false, false),
  ('gear.chest.mahkota', 'gear', null, false, false),
  ('gear.chest.rival', 'gear', null, false, false),
  ('gear.eyes.mahkota', 'gear', null, false, false),
  ('gear.eyes.rival', 'gear', null, false, false),
  ('gear.hair.mahkota', 'gear', null, false, false),
  ('gear.hair.rival', 'gear', null, false, false),
  ('gear.helm.mahkota', 'gear', null, false, false),
  ('gear.helm.rival', 'gear', null, false, false),
  ('gear.legs.mahkota', 'gear', null, false, false),
  ('gear.legs.rival', 'gear', null, false, false),
  ('gear.shoulder.mahkota', 'gear', null, false, false),
  ('gear.shoulder.rival', 'gear', null, false, false),
  ('gear.top.mahkota', 'gear', null, false, false),
  ('gear.top.rival', 'gear', null, false, false),
  ('gear.weapon.mahkota', 'gear', null, false, false),
  ('gear.weapon.rival', 'gear', null, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;

update public.item_catalog set gender = null where id in (select item_id from (values
  ('gear.boots.mahkota'),
  ('gear.boots.rival'),
  ('gear.cape.mahkota'),
  ('gear.cape.rival'),
  ('gear.chest.mahkota'),
  ('gear.chest.rival'),
  ('gear.eyes.mahkota'),
  ('gear.eyes.rival'),
  ('gear.hair.mahkota'),
  ('gear.hair.rival'),
  ('gear.helm.mahkota'),
  ('gear.helm.rival'),
  ('gear.legs.mahkota'),
  ('gear.legs.rival'),
  ('gear.shoulder.mahkota'),
  ('gear.shoulder.rival'),
  ('gear.top.mahkota'),
  ('gear.top.rival'),
  ('gear.weapon.mahkota'),
  ('gear.weapon.rival')
) as v(item_id));

insert into public.pvp_unlocks(item_id, min_wins) values
  ('gear.boots.mahkota', 10),
  ('gear.boots.rival', 20),
  ('gear.cape.mahkota', 10),
  ('gear.cape.rival', 20),
  ('gear.chest.mahkota', 10),
  ('gear.chest.rival', 20),
  ('gear.eyes.mahkota', 10),
  ('gear.eyes.rival', 20),
  ('gear.hair.mahkota', 10),
  ('gear.hair.rival', 20),
  ('gear.helm.mahkota', 10),
  ('gear.helm.rival', 20),
  ('gear.legs.mahkota', 10),
  ('gear.legs.rival', 20),
  ('gear.shoulder.mahkota', 10),
  ('gear.shoulder.rival', 20),
  ('gear.top.mahkota', 10),
  ('gear.top.rival', 20),
  ('gear.weapon.mahkota', 10),
  ('gear.weapon.rival', 20)
on conflict (item_id) do update set min_wins = excluded.min_wins;

-- ============ claim_pvp_unlocks: klaim satu set sekaligus ============
-- Hasil ok     : {ok:true, wins, granted:[id baru], already:[id sudah dimiliki], locked:[{item_id, min_wins}]}
-- Hasil gagal  : {ok:false, reason:'tidak-tersedia'} bila daftar kosong/null, > 40 id, ada elemen null, atau ada id yang bukan item PVP.
create or replace function public.claim_pvp_unlocks(p_item_ids text[])
returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare
  c_max   constant int := 40;
  v_uid     uuid := auth.uid();
  v_ids     text[];
  v_wins    int;
  v_granted text[] := '{}';
  v_already text[] := '{}';
  v_locked  jsonb  := '[]'::jsonb;
  r         record;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_item_ids is null or cardinality(p_item_ids) = 0 or cardinality(p_item_ids) > c_max
     or exists (select 1 from unnest(p_item_ids) x where x is null) then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  select array_agg(distinct x order by x) into v_ids from unnest(p_item_ids) x;
  if (select count(*) from public.pvp_unlocks where item_id = any (v_ids)) <> cardinality(v_ids) then
    return jsonb_build_object('ok', false, 'reason', 'tidak-tersedia');
  end if;

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  select pvp_wins into v_wins from public.player_stats where user_id = v_uid for update;

  for r in select u.item_id, u.min_wins from public.pvp_unlocks u where u.item_id = any (v_ids) order by u.item_id loop
    if v_wins < r.min_wins then
      v_locked := v_locked || jsonb_build_array(jsonb_build_object('item_id', r.item_id, 'min_wins', r.min_wins));
    elsif exists (select 1 from public.player_inventory where user_id = v_uid and item_id = r.item_id) then
      v_already := v_already || r.item_id;
    else
      insert into public.player_inventory(user_id, item_id) values (v_uid, r.item_id) on conflict do nothing;
      v_granted := v_granted || r.item_id;
    end if;
  end loop;

  return jsonb_build_object('ok', true, 'wins', v_wins, 'granted', to_jsonb(v_granted), 'already', to_jsonb(v_already), 'locked', v_locked);
end;
$$;
revoke all on function public.claim_pvp_unlocks(text[]) from public, anon;
grant execute on function public.claim_pvp_unlocks(text[]) to authenticated;

-- ============ _appearance_normalize: wajah & rambut katalog wajib dimiliki ============
create or replace function public._appearance_normalize(p_user uuid, p_look jsonb, p_equipped jsonb, p_dye jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c_id constant text := '^[a-z0-9_]{1,24}$';
  v_look jsonb := null; v_part text; v_o jsonb; v_h numeric := 1; v_b numeric := 1; v_body jsonb;
  v_eq jsonb := '{}'::jsonb; v_gd jsonb := '{}'::jsonb; r record; v_slot text;
begin
  if p_look is not null and jsonb_typeof(p_look) <> 'null' then
    if jsonb_typeof(p_look) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if jsonb_typeof(p_look -> 'gender') is distinct from 'string' or (p_look ->> 'gender') not in ('m', 'f') then return public._bad('data-tidak-valid'); end if;
    if jsonb_typeof(p_look -> 'skin') is distinct from 'string' or (p_look ->> 'skin') !~ '^s[1-5]$' then return public._bad('data-tidak-valid'); end if;
    v_look := jsonb_build_object('gender', p_look ->> 'gender', 'skin', p_look ->> 'skin');
    foreach v_part in array array['eyes', 'hair'] loop
      v_o := p_look -> v_part;
      if jsonb_typeof(v_o) is distinct from 'object' or jsonb_typeof(v_o -> 'id') is distinct from 'string' or jsonb_typeof(v_o -> 'dye') is distinct from 'string'
         or (v_o ->> 'id') !~ c_id or (v_o ->> 'dye') !~ c_id then return public._bad('data-tidak-valid'); end if;
      -- wajah/rambut yang ada di katalog (mis. set PVP) hanya boleh dipakai bila dimiliki; yang tidak ada di katalog = dasar penampilan (gratis)
      if exists (select 1 from public.item_catalog c where c.id = 'gear.' || v_part || '.' || (v_o ->> 'id') and c.kind = 'gear')
         and not public._owns_item(p_user, 'gear.' || v_part || '.' || (v_o ->> 'id')) then
        return public._bad('belum-dimiliki', 'gear.' || v_part || '.' || (v_o ->> 'id'));
      end if;
      v_look := v_look || jsonb_build_object(v_part, jsonb_build_object('id', v_o ->> 'id', 'dye', v_o ->> 'dye'));
    end loop;
    v_body := p_look -> 'body';
    if v_body is not null and jsonb_typeof(v_body) = 'object' then
      if jsonb_typeof(v_body -> 'height') = 'number' and (v_body ->> 'height')::numeric > 0 then v_h := (v_body ->> 'height')::numeric; end if;
      if jsonb_typeof(v_body -> 'build')  = 'number' and (v_body ->> 'build')::numeric  > 0 then v_b := (v_body ->> 'build')::numeric; end if;
    end if;
    v_look := v_look || jsonb_build_object('body', jsonb_build_object('height', least(1.1, greatest(0.9, v_h)), 'build', least(1.15, greatest(0.9, v_b))));
  end if;

  if p_equipped is not null and jsonb_typeof(p_equipped) <> 'null' then
    if jsonb_typeof(p_equipped) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if (select count(*) from jsonb_object_keys(p_equipped)) > 60 then return public._bad('data-tidak-valid'); end if;
    for r in select key, value from jsonb_each(p_equipped) loop
      if jsonb_typeof(r.value) <> 'string' then return public._bad('data-tidak-valid'); end if;
      v_slot := public._item_equip_slot(r.value #>> '{}');
      if v_slot is null or v_slot <> r.key then return public._bad('slot-tidak-cocok', r.value #>> '{}'); end if;
      if not public._owns_item(p_user, r.value #>> '{}') then return public._bad('belum-dimiliki', r.value #>> '{}'); end if;
      v_eq := v_eq || jsonb_build_object(r.key, r.value);
    end loop;
  end if;

  if p_dye is not null and jsonb_typeof(p_dye) <> 'null' then
    if jsonb_typeof(p_dye) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if (select count(*) from jsonb_object_keys(p_dye)) > 120 then return public._bad('data-tidak-valid'); end if;
    for r in select key, value from jsonb_each(p_dye) loop
      if jsonb_typeof(r.value) <> 'string' or (r.value #>> '{}') !~ c_id then return public._bad('data-tidak-valid'); end if;
      if not exists (select 1 from public.item_catalog c where c.id = r.key and c.kind = 'gear') then return public._bad('item-tidak-dikenal', left(r.key, 60)); end if;
      if not public._owns_item(p_user, r.key) then return public._bad('belum-dimiliki', r.key); end if;
      v_gd := v_gd || jsonb_build_object(r.key, r.value);
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'look', v_look, 'equipped', v_eq, 'gear_dye', v_gd);
end;
$$;


-- ---------------------------------------------------------------------------
-- >>> 202611360001_tambang_upgrade_koin.sql
-- ---------------------------------------------------------------------------
-- Tambang: UPGRADE (Kecepatan & Peti) dibayar KOIN, bukan Emerald. Buka slot tetap Emerald, Percepat tetap Koin.
-- Terapkan SETELAH 202611280001_economy_phase3_gems.sql. Aman diulang (create or replace); data pemain tidak diubah.
-- Harga koin sengaja mahal (Emerald tetap hasil eksklusif tambang): naik KE Lv2..5, dikali faktor slot 1,0 / 1,5 / 2,0.
--   Lv3 sudah 50.000 (slot 1). Kecepatan: 10.000 / 50.000 / 150.000 / 400.000   Peti: 8.000 / 50.000 / 130.000 / 350.000

create or replace function public._mine_up_cost(p_kind text, p_slot int, p_to int) returns bigint
language sql immutable as $$
  select round(
    case p_kind when 'speed' then (array[0, 10000, 50000, 150000, 400000]::numeric[])[p_to]
                when 'cap'   then (array[0, 8000, 50000, 130000, 350000]::numeric[])[p_to] end
    * (array[1.0, 1.5, 2.0]::numeric[])[p_slot])::bigint
$$;

create or replace function public.mine_upgrade(p_slot int, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_mines; v_coins bigint; v_lv int; v_cost bigint; v_res jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_slot is null or p_slot not between 1 and 3 then return jsonb_build_object('ok', false, 'reason', 'slot-tidak-valid'); end if;
  if p_kind is null or p_kind not in ('speed', 'cap') then return jsonb_build_object('ok', false, 'reason', 'jenis-tidak-valid'); end if;
  perform public._wallet_ensure(v_uid);
  select coins into v_coins from public.player_wallet where user_id = v_uid for update;
  select * into r from public.player_mines where user_id = v_uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  v_lv := case p_kind when 'speed' then r.speed_lv else r.cap_lv end;
  if v_lv >= 5 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
  v_cost := public._mine_up_cost(p_kind, p_slot, v_lv + 1);
  if v_coins < v_cost then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang', 'butuh', v_cost, 'coins', v_coins); end if;
  v_res := public._wallet_apply(v_uid, -v_cost, 0, 'mine_upgrade', 'slot:' || p_slot || ':' || p_kind || ':' || (v_lv + 1));
  -- selesaikan produksi dengan laju LAMA sampai sekarang, baru ganti level
  update public.player_mines set
    stock = public._mine_stock_now(r), stock_at = now(),
    speed_lv = case when p_kind = 'speed' then v_lv + 1 else speed_lv end,
    cap_lv   = case when p_kind = 'cap'   then v_lv + 1 else cap_lv end
  where user_id = v_uid and slot = p_slot;
  return v_res || jsonb_build_object('slot_data', public._mine_slot_json(v_uid, p_slot));
end;
$$;
revoke all on function public.mine_upgrade(int, text) from public, anon;
grant execute on function public.mine_upgrade(int, text) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611370001_chest_shop.sql
-- ---------------------------------------------------------------------------
-- Chest di SHOP aktif: beli chest (Kayu/Perak/Emas/Diamond) -> masuk penyimpanan chest (maks 10), dibuka lewat page Chest
-- (timer + percepat gem, hadiah diundi server saat diambil) -- sama persis dengan chest harian.
--   * Harga ada di _chest_shop() (HANYA di sini; klien hanya menampilkan). Kayu 90 koin | Perak 250 koin | Emas 600 koin | Diamond 25 gem.
--     Rata-rata hadiah sengaja di bawah harga (sink koin/gem): Kayu ~75 koin, Perak ~205 koin-setara, Emas ~475 koin-setara, Diamond ~1100 koin-setara (2 gem + 800-1200 koin).
--   * Jenis baru 'diamond': waktu buka 8 jam. Waktu buka semua jenis ada di _chest_open_secs() (chest harian tetap hanya wood/silver/gold di _chest_defs()).
--   * Pembayaran idempoten lewat dompet (reason 'chest_buy', kunci 'buy:<id chest>'); saldo/penuh dicek SEBELUM chest dibuat.
-- Mendefinisi ulang _chest_roll, _chest_json, chest_start dari 202611330001 (isi sama + dukungan 'diamond').

alter table public.player_chest drop constraint if exists player_chest_kind_check;
alter table public.player_chest add constraint player_chest_kind_check check (kind in ('wood', 'silver', 'gold', 'diamond'));

create or replace function public._chest_open_secs(p_kind text) returns int
language sql immutable as $$
  select case p_kind when 'wood' then 600 when 'silver' then 3600 when 'gold' then 14400 when 'diamond' then 28800 else 3600 end
$$;
revoke all on function public._chest_open_secs(text) from public, anon, authenticated;

create or replace function public._chest_shop() returns table(kind text, coins int, gems int)
language sql immutable as $$
  select * from (values
    ('wood',     90,  0),
    ('silver',  250,  0),
    ('gold',    600,  0),
    ('diamond',   0, 25)
  ) v(kind, coins, gems)
$$;
revoke all on function public._chest_shop() from public, anon, authenticated;

-- Undi hadiah. Kayu 50-100 koin | Silver 150-250 koin, 10% +1 gem | Gold 350-500 koin + 1 gem | Diamond 800-1200 koin + 2 gem. XP 10/25/60/150.
create or replace function public._chest_roll(p_kind text) returns jsonb
language plpgsql volatile as $$
declare v_c int; v_g int := 0; v_x int;
begin
  if p_kind = 'wood' then
    v_c := 50 + floor(random() * 51)::int;  v_x := 10;
  elsif p_kind = 'silver' then
    v_c := 150 + floor(random() * 101)::int; v_x := 25;
    if random() < 0.10 then v_g := 1; end if;
  elsif p_kind = 'gold' then
    v_c := 350 + floor(random() * 151)::int; v_x := 60; v_g := 1;
  elsif p_kind = 'diamond' then
    v_c := 800 + floor(random() * 401)::int; v_x := 150; v_g := 2;
  else
    raise exception 'BAD_CHEST_KIND';
  end if;
  return jsonb_build_object('coins', v_c, 'gems', v_g, 'xp', v_x);
end;
$$;
revoke all on function public._chest_roll(text) from public, anon, authenticated;

create or replace function public._chest_json(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_d public.player_chest_daily; v_plays int := public._chest_plays_today(p_user);
  v_daily jsonb; v_list jsonb; v_cnt int; v_open int;
begin
  select * into v_d from public.player_chest_daily where user_id = p_user;

  select jsonb_agg(jsonb_build_object(
           'kind', d.kind, 'need', d.need_plays, 'progress', least(d.need_plays, v_plays),
           'status', case when d.kind = any(coalesce(v_d.claimed, '{}')) then 'claimed'
                          when v_plays >= d.need_plays then 'ready' else 'todo' end) order by d.ord)
    into v_daily from public._chest_defs() d;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id, 'kind', c.kind,
           'status', case when c.status = 'opening' and c.open_ready_at <= now() then 'ready' else c.status end,
           'open_secs', public._chest_open_secs(c.kind),
           'seconds_left', case when c.status = 'opening' then greatest(0, ceil(extract(epoch from (c.open_ready_at - now())))::int) else public._chest_open_secs(c.kind) end,
           'skip_cost', case when c.status = 'opening'
                             then public._chest_skip_cost(greatest(0, ceil(extract(epoch from (c.open_ready_at - now())))::int)) else 0 end
         ) order by c.id), '[]'::jsonb)
    into v_list
    from public.player_chest c
   where c.user_id = p_user and c.status <> 'collected';

  select count(*)::int, count(*) filter (where status = 'opening')::int
    into v_cnt, v_open from public.player_chest where user_id = p_user and status <> 'collected';

  return jsonb_build_object('day', coalesce(v_d.day, public._wib_today()), 'seconds_to_reset', public._secs_to_wib_reset(),
    'plays_today', v_plays, 'daily', v_daily,
    'all_claimed', coalesce((select bool_and(d.kind = any(coalesce(v_d.claimed, '{}'))) from public._chest_defs() d), false),
    'max_storage', 10, 'max_open', 3, 'count', v_cnt, 'opening', v_open, 'chests', v_list);
end;
$$;
revoke all on function public._chest_json(uuid) from public, anon, authenticated;

create or replace function public.chest_start(p_id bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_c public.player_chest; v_open int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select * into v_c from public.player_chest where id = p_id and user_id = v_uid for update;
  if not found or v_c.status = 'collected' then return jsonb_build_object('ok', false, 'reason', 'tidak-ada'); end if;
  if v_c.status = 'opening' then return jsonb_build_object('ok', false, 'reason', 'sudah-dibuka'); end if;
  select count(*)::int into v_open from public.player_chest where user_id = v_uid and status = 'opening';
  if v_open >= 3 then return jsonb_build_object('ok', false, 'reason', 'slot-penuh'); end if;

  update public.player_chest
     set status = 'opening', open_started_at = now(), open_ready_at = now() + make_interval(secs => public._chest_open_secs(v_c.kind))
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_start(bigint) from public, anon;
grant execute on function public.chest_start(bigint) to authenticated;

-- ============ Beli chest di shop ============
create or replace function public.chest_buy(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_p record; v_wal public.player_wallet; v_cnt int; v_id bigint; v_w jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into v_p from public._chest_shop() where kind = p_kind;
  if not found then raise exception 'BAD_CHEST_KIND'; end if;
  perform public._wallet_ensure(v_uid);
  select * into v_wal from public.player_wallet where user_id = v_uid for update;

  select count(*)::int into v_cnt from public.player_chest where user_id = v_uid and status <> 'collected';
  if v_cnt >= 10 then return jsonb_build_object('ok', false, 'reason', 'penuh'); end if;
  if v_wal.coins < v_p.coins then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if;
  if v_wal.gems  < v_p.gems  then return jsonb_build_object('ok', false, 'reason', 'gem-kurang'); end if;

  insert into public.player_chest(user_id, kind, source) values (v_uid, p_kind, 'shop') returning id into v_id;
  v_w := public._wallet_apply(v_uid, -v_p.coins, -v_p.gems, 'chest_buy', 'buy:' || v_id);
  return jsonb_build_object('ok', true, 'kind', p_kind, 'id', v_id, 'price_coins', v_p.coins, 'price_gems', v_p.gems,
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_buy(text) from public, anon;
grant execute on function public.chest_buy(text) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611380001_chest_buy_instant.sql
-- ---------------------------------------------------------------------------
-- Chest yang DIBELI di shop langsung terbuka (tanpa timer, tanpa masuk penyimpanan): bayar -> hadiah diundi & dibayar dalam satu transaksi.
-- (Timer + penyimpanan hanya untuk chest yang DIDAPAT: chest harian.) Menggantikan chest_buy dari 202611370001; harga tetap di _chest_shop(), hadiah di _chest_roll().
--   * Dua baris ledger idempoten: 'chest_buy' (kunci 'buy:<id>') = harga, 'chest' (kunci 'collect:<id>') = hadiah. Saldo dicek SEBELUM apa pun dibuat.
--   * Baris player_chest dicatat langsung berstatus 'collected' (source 'shop') sebagai id transaksi; tidak memakai slot penyimpanan (maks 10) maupun slot proses (maks 3).
--   * Menambah player_stats.chests + XP chest, sama seperti mengambil chest harian.
create or replace function public.chest_buy(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_p record; v_wal public.player_wallet; v_id bigint; v_rw jsonb; v_xp int; v_w jsonb;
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

  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats
     set chests = chests + 1, xp = xp + v_xp, level = public.level_from_xp(xp + v_xp), updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'kind', p_kind, 'id', v_id, 'price_coins', v_p.coins, 'price_gems', v_p.gems,
           'coins', (v_rw ->> 'coins')::int, 'gems', (v_rw ->> 'gems')::int, 'xp', v_xp,
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.chest_buy(text) from public, anon;
grant execute on function public.chest_buy(text) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611390001_daily_reward_30.sql
-- ---------------------------------------------------------------------------
-- Login harian 30 hari (dari 7 hari). Idempotent (create or replace / drop constraint if exists).
--   * Streak KETAT: bolos 1 hari (tanggal WIB) -> kembali ke Hari 1. Aturan ini sudah ada di _daily_effective_claimed; hanya batas putaran 7 -> 30.
--   * Hari 1-7 TIDAK berubah (nominal sama dengan fase 1), jadi pemain yang sedang di tengah putaran lama tidak dirugikan:
--     akun dengan claimed = 7 yang login tanpa bolos kini lanjut ke Hari 8, bukan mulai dari 1.
--   * Setelah Hari 30 putaran mulai lagi dari Hari 1.
--   * Tabel hadiah ada di SATU tempat: _daily_reward_for(hari). Klien (assets/js/pages/hadiah-misi.js, array R) hanya label tampilan;
--     tests/daily-reward-30.test.js memastikan keduanya sama. Tipe: coin | gem | box (Mystery Box, +1 box) | mix (koin + gem).
--
--   Hari : hadiah
--    1: 300 koin        2: 500 koin        3: Mystery Box     4: 5 gem          5: 800 koin       6: 10 gem        7: 2.000 koin + 15 gem
--    8: 400 koin        9: 600 koin       10: 8 gem          11: 1.000 koin    12: Mystery Box   13: 12 gem      14: 3.000 koin + 20 gem
--   15: 500 koin       16: 700 koin       17: 10 gem         18: 1.200 koin    19: Mystery Box   20: 15 gem      21: 4.000 koin + 25 gem
--   22: 600 koin       23: 800 koin       24: 12 gem         25: FRAME         26: Mystery Box   27: 18 gem      28: 3.000 koin + 20 gem
--   29: 2.000 koin     30: 6.000 koin + 50 gem
--   (Hari 25 sekarang = 1 Frame eksklusif, hadiah tersendiri; kalau semua frame sudah dimiliki diganti 1.500 koin. Lihat bawah.)
--
-- Frame Hari 25: ada 15 frame hadiah (urutan di _daily_frame_order). Tiap kali pemain mencapai Hari 25 dia mendapat frame
-- pertama dalam urutan yang BELUM dimilikinya: putaran ke-1 = Naga Api, ke-2 = Batu Tua, dst. Setelah semuanya dimiliki,
-- Hari 25 diganti 1.500 koin (nominal lama Hari 25). Harga null + bukan starter = tidak bisa dibeli di Toko; hanya claim_daily_reward yang memberikannya.
-- (Sumber kebenaran katalog klien: assets/js/item-catalog.js; tools/wallet/gen-item-seed.js --check menjaganya sama.)
insert into public.item_catalog(id, kind, price_coins, starter, stackable) values
  ('frame.nagaapi', 'frame', null, false, false),
  ('frame.batutua', 'frame', null, false, false),
  ('frame.perunggu', 'frame', null, false, false),
  ('frame.tembagaukir', 'frame', null, false, false),
  ('frame.peraksayap', 'frame', null, false, false),
  ('frame.emasrubi', 'frame', null, false, false),
  ('frame.kristalsafir', 'frame', null, false, false),
  ('frame.zamrudrambat', 'frame', null, false, false),
  ('frame.rubikerajaan', 'frame', null, false, false),
  ('frame.batusenja', 'frame', null, false, false),
  ('frame.bintangsafir', 'frame', null, false, false),
  ('frame.hutanzamrud', 'frame', null, false, false),
  ('frame.mahkotarubi', 'frame', null, false, false),
  ('frame.bayanganender', 'frame', null, false, false),
  ('frame.sayapsurgawi', 'frame', null, false, false)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, starter = excluded.starter, stackable = excluded.stackable;

create or replace function public._daily_frame_order() returns text[]
language sql immutable as $$
  select array[
  'frame.nagaapi',
  'frame.batutua',
  'frame.perunggu',
  'frame.tembagaukir',
  'frame.peraksayap',
  'frame.emasrubi',
  'frame.kristalsafir',
  'frame.zamrudrambat',
  'frame.rubikerajaan',
  'frame.batusenja',
  'frame.bintangsafir',
  'frame.hutanzamrud',
  'frame.mahkotarubi',
  'frame.bayanganender',
  'frame.sayapsurgawi'
  ]
$$;
revoke all on function public._daily_frame_order() from public, anon, authenticated;

alter table public.player_daily_reward drop constraint if exists player_daily_reward_claimed_check;
alter table public.player_daily_reward add constraint player_daily_reward_claimed_check check (claimed between 0 and 30);

-- Hari putaran yang sah SEKARANG (tanpa menulis): lewat sehari (WIB) atau putaran 30 hari selesai -> mulai Hari 1.
create or replace function public._daily_effective_claimed(p_claimed int, p_last date) returns int
language sql stable as $$
  select case when p_last is null then 0
              when public._wib_today() - p_last > 1 or p_claimed >= 30 then 0
              else p_claimed end
$$;
revoke all on function public._daily_effective_claimed(int, date) from public, anon, authenticated;

-- Tabel hadiah 30 hari -> (tipe, koin, gem). Hari di luar 1..30 jatuh ke Hari 1.
create or replace function public._daily_reward_for(p_day int) returns table(type text, coins bigint, gems bigint)
language sql immutable as $$
  select v.type, v.coins::bigint, v.gems::bigint
    from (values
      ( 1,'coin',  300,  0), ( 2,'coin',  500,  0), ( 3,'box',     0,  0), ( 4,'gem',     0,  5), ( 5,'coin',  800,  0),
      ( 6,'gem',     0, 10), ( 7,'mix',  2000, 15), ( 8,'coin',  400,  0), ( 9,'coin',  600,  0), (10,'gem',     0,  8),
      (11,'coin', 1000,  0), (12,'box',     0,  0), (13,'gem',     0, 12), (14,'mix',  3000, 20), (15,'coin',  500,  0),
      (16,'coin',  700,  0), (17,'gem',     0, 10), (18,'coin', 1200,  0), (19,'box',     0,  0), (20,'gem',     0, 15),
      (21,'mix',  4000, 25), (22,'coin',  600,  0), (23,'coin',  800,  0), (24,'gem',     0, 12), (25,'frame',   0,  0),
      (26,'box',     0,  0), (27,'gem',     0, 18), (28,'mix',  3000, 20), (29,'coin', 2000,  0), (30,'mix',  6000, 50)
    ) as v(day, type, coins, gems)
   where v.day = case when p_day between 1 and 30 then p_day else 1 end
$$;
revoke all on function public._daily_reward_for(int) from public, anon, authenticated;

create or replace function public.claim_daily_reward() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid   uuid := auth.uid();
  v_today date := public._wib_today();
  v_r     public.player_daily_reward;
  v_idx   int;
  v_dc    bigint := 0;
  v_dg    bigint := 0;
  v_type  text;
  v_item  text := null;
  v_res   jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;    -- serialisasi klaim per akun
  insert into public.player_daily_reward(user_id) values (v_uid) on conflict (user_id) do nothing;
  select * into v_r from public.player_daily_reward where user_id = v_uid for update;

  if v_r.last_claim_date = v_today then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim', 'seconds_to_reset', public._secs_to_wib_reset());
  end if;

  v_idx := public._daily_effective_claimed(v_r.claimed, v_r.last_claim_date);   -- 0..29

  select r.type, r.coins, r.gems into v_type, v_dc, v_dg from public._daily_reward_for(v_idx + 1) r;

  -- Hari 25 (type 'frame'): frame eksklusif pertama dalam urutan yang belum dimiliki; semua sudah dimiliki -> 1.500 koin.
  if v_type = 'frame' then
    select t.f into v_item
      from unnest(public._daily_frame_order()) with ordinality as t(f, n)
     where not exists (select 1 from public.player_inventory i where i.user_id = v_uid and i.item_id = t.f)
     order by t.n limit 1;
    if v_item is null then v_dc := 1500; end if;
  end if;

  -- Kunci idempoten per tanggal WIB: klaim kedua di hari yang sama tidak mungkin, walau logika streak salah.
  v_res := public._wallet_apply(v_uid, v_dc, v_dg, 'daily', v_today::text);
  if (v_res ->> 'duplicate')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'sudah-klaim', 'seconds_to_reset', public._secs_to_wib_reset());
  end if;

  update public.player_daily_reward
     set claimed = v_idx + 1, last_claim_date = v_today, box = box + (case when v_type = 'box' then 1 else 0 end),
         updated_at = now()
   where user_id = v_uid;

  if v_item is not null then
    insert into public.player_inventory(user_id, item_id) values (v_uid, v_item) on conflict do nothing;
  end if;

  return jsonb_build_object('ok', true, 'day', v_idx + 1, 'type', v_type, 'item', v_item, 'duplicate', false,
                            'coins', v_dc, 'gems', v_dg, 'box', v_type = 'box',
                            'wallet_coins', (v_res ->> 'coins')::bigint, 'wallet_gems', (v_res ->> 'gems')::bigint,
                            'seconds_to_reset', public._secs_to_wib_reset());
end;
$$;
revoke all on function public.claim_daily_reward() from public, anon;
grant execute on function public.claim_daily_reward() to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611400001_chest_power.sql
-- ---------------------------------------------------------------------------
-- Chest bisa memberi POWER (masuk stok akun, player_inventory.qty +1, maks 999) + hadiah Diamond dibesarkan.
--   * Peluang Power per chest: Kayu 5% | Perak 12% | Emas 20% | Diamond 35%. Jenis Power diundi dari item_catalog (kind 'powerup') dengan
--     bobot ~ 1/harga: Power murah lebih sering, Power mahal (Nether Star dst.) langka. Rata-rata nilai ~146 koin.
--   * Hadiah Diamond: 1000-1400 koin + 3 gem + 200 XP (sebelumnya 800-1200 koin + 2 gem + 150 XP). Hadiah lain tidak berubah.
--   * Respons chest_collect / chest_buy menambah 'power' (id item atau null). Mendefinisi ulang _chest_roll, chest_collect, chest_buy.

create or replace function public._chest_roll(p_kind text) returns jsonb
language plpgsql volatile as $$
declare v_c int; v_g int := 0; v_x int; v_pc numeric; v_pw text;
begin
  if p_kind = 'wood' then
    v_c := 50 + floor(random() * 51)::int;  v_x := 10; v_pc := 0.05;
  elsif p_kind = 'silver' then
    v_c := 150 + floor(random() * 101)::int; v_x := 25; v_pc := 0.12;
    if random() < 0.10 then v_g := 1; end if;
  elsif p_kind = 'gold' then
    v_c := 350 + floor(random() * 151)::int; v_x := 60; v_g := 1; v_pc := 0.20;
  elsif p_kind = 'diamond' then
    v_c := 1000 + floor(random() * 401)::int; v_x := 200; v_g := 3; v_pc := 0.35;
  else
    raise exception 'BAD_CHEST_KIND';
  end if;
  if random() < v_pc then   -- undian berbobot 1/harga (perlombaan eksponensial: kunci = -ln(u) * harga, terkecil menang)
    select id into v_pw from public.item_catalog
     where kind = 'powerup' and price_coins is not null
     order by (-ln(1 - random())) * price_coins limit 1;
  end if;
  return jsonb_build_object('coins', v_c, 'gems', v_g, 'xp', v_x, 'power', v_pw);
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
  if v_c.status <> 'opening' then return jsonb_build_object('ok', false, 'reason', 'belum-dibuka'); end if;
  if v_c.open_ready_at > now() then return jsonb_build_object('ok', false, 'reason', 'belum-siap'); end if;

  v_rw := public._chest_roll(v_c.kind);
  v_xp := (v_rw ->> 'xp')::int;
  v_w := public._wallet_apply(v_uid, (v_rw ->> 'coins')::bigint, (v_rw ->> 'gems')::bigint, 'chest', 'collect:' || p_id);
  if (v_w ->> 'duplicate')::boolean then return jsonb_build_object('ok', false, 'reason', 'sudah-diambil'); end if;

  v_pw := v_rw ->> 'power';
  if v_pw is not null then   -- Power hadiah masuk stok akun (maks 999 per jenis)
    insert into public.player_inventory(user_id, item_id, qty) values (v_uid, v_pw, 1)
      on conflict (user_id, item_id) do update set qty = least(999, public.player_inventory.qty + 1);
  end if;

  update public.player_chest set status = 'collected', collected_at = now() where id = p_id;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats
     set chests = chests + 1, xp = xp + v_xp, level = public.level_from_xp(xp + v_xp), updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'id', p_id, 'kind', v_c.kind,
           'coins', (v_rw ->> 'coins')::int, 'gems', (v_rw ->> 'gems')::int, 'xp', v_xp, 'power', v_pw,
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
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats
     set chests = chests + 1, xp = xp + v_xp, level = public.level_from_xp(xp + v_xp), updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'kind', p_kind, 'id', v_id, 'price_coins', v_p.coins, 'price_gems', v_p.gems,
           'coins', (v_rw ->> 'coins')::int, 'gems', (v_rw ->> 'gems')::int, 'xp', v_xp, 'power', v_pw,
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint);
end;
$$;
revoke all on function public.chest_buy(text) from public, anon;
grant execute on function public.chest_buy(text) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611410001_hearts.sql
-- ---------------------------------------------------------------------------
-- Hati / nyawa (tahap 1, SERVER-SIDE): tiap pemain punya 5 hati, 1 hati terpakai tiap match dimulai (semua mode),
-- terisi lagi otomatis 1 hati per 5 menit sampai penuh (5). Terapkan SETELAH 202611400001_chest_power.sql (hanya butuh auth.users + auth.uid()).
--
--   Isi ulang dihitung MALAS (lazy) dari jam server: tanpa cron. Klien tidak pernah mengirim jumlah/waktu.
--   hearts boleh > 5 (disiapkan untuk hadiah teman/chest di tahap berikutnya): isi ulang otomatis hanya berjalan saat hearts < 5.
--   regen_at = awal hitungan 5 menit berikutnya; saat hati terpakai dari kondisi penuh, hitungan dimulai dari sekarang.
--   Angka ada di _hearts_max() / _hearts_regen_secs() (satu-satunya tempat); hearts_get() mengirimnya ke klien.

create table if not exists public.player_hearts (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  hearts     int not null default 5 check (hearts >= 0),
  regen_at   timestamptz not null default now(),
  created_at timestamptz not null default now()
);
alter table public.player_hearts enable row level security;          -- tanpa policy: hanya lewat RPC security definer
revoke all on public.player_hearts from public, anon, authenticated;

create or replace function public._hearts_max() returns int language sql immutable as $$ select 5 $$;
create or replace function public._hearts_regen_secs() returns int language sql immutable as $$ select 300 $$;   -- 1 hati / 5 menit

create or replace function public._hearts_ensure(p_user uuid) returns void
language sql security definer set search_path = public as $$
  insert into public.player_hearts(user_id) values (p_user) on conflict (user_id) do nothing
$$;

-- Jumlah hati SAAT INI (tanpa menulis): stok + isi ulang yang sudah berjalan, dibatasi 5 (kecuali stok memang > 5).
create or replace function public._hearts_now(r public.player_hearts) returns int
language sql stable as $$
  select case when r.hearts >= public._hearts_max() then r.hearts
    else least(public._hearts_max(),
               r.hearts + floor(greatest(extract(epoch from (now() - r.regen_at)), 0) / public._hearts_regen_secs())::int)
  end
$$;

create or replace function public._hearts_json(r public.player_hearts) returns jsonb
language plpgsql stable as $$
declare v_h int := public._hearts_now(r); v_next int;
begin
  if v_h >= public._hearts_max() then v_next := null;
  else v_next := public._hearts_regen_secs()
               - (floor(greatest(extract(epoch from (now() - r.regen_at)), 0))::bigint % public._hearts_regen_secs())::int;
  end if;
  return jsonb_build_object('ok', true, 'hearts', v_h, 'max', public._hearts_max(),
                            'regen_secs', public._hearts_regen_secs(), 'next_in_secs', v_next);
end;
$$;
revoke all on function public._hearts_max(), public._hearts_regen_secs(), public._hearts_ensure(uuid),
  public._hearts_now(public.player_hearts), public._hearts_json(public.player_hearts) from public, anon, authenticated;

create or replace function public.hearts_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_hearts;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._hearts_ensure(v_uid);
  select * into r from public.player_hearts where user_id = v_uid;
  return public._hearts_json(r);
end;
$$;
revoke all on function public.hearts_get() from public, anon;
grant execute on function public.hearts_get() to authenticated;

-- Potong 1 hati saat match dimulai. Habis -> {ok:false, reason:'hati-habis'} + next_in_secs.
create or replace function public.hearts_consume() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_hearts; v_cur int; v_gain int;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._hearts_ensure(v_uid);
  select * into r from public.player_hearts where user_id = v_uid for update;
  v_cur := public._hearts_now(r);
  if v_cur < 1 then
    return public._hearts_json(r) || jsonb_build_object('ok', false, 'reason', 'hati-habis');
  end if;
  if v_cur >= public._hearts_max() then
    -- penuh (atau lebih): hitungan 5 menit baru mulai dari sekarang
    update public.player_hearts set hearts = v_cur - 1, regen_at = now() where user_id = v_uid;
  else
    -- sebagian sudah terisi: simpan hasil isi ulang, sisa menit menuju hati berikutnya tetap berjalan
    v_gain := v_cur - r.hearts;
    update public.player_hearts
       set hearts = v_cur - 1, regen_at = r.regen_at + make_interval(secs => v_gain * public._hearts_regen_secs())
     where user_id = v_uid;
  end if;
  select * into r from public.player_hearts where user_id = v_uid;
  return public._hearts_json(r) || jsonb_build_object('consumed', 1);
end;
$$;
revoke all on function public.hearts_consume() from public, anon;
grant execute on function public.hearts_consume() to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611420001_tos_acceptance.sql
-- ---------------------------------------------------------------------------
-- Persetujuan Ketentuan Layanan + Kebijakan Privasi (SERVER-SIDE), satu catatan per akun.
-- Terapkan SETELAH 202611410001_hearts.sql (hanya butuh auth.users + auth.uid()).
--
--   Versi TOS terbaru ada di _tos_current_version() (satu-satunya tempat di server). Naikkan angkanya saat teks TOS/Privasi berubah:
--   semua akun dengan tos_version lebih kecil akan diminta konfirmasi lagi di Lobby. Klien (assets/js/services/tos-service.js) menyimpan
--   salinan angka yang sama (FALLBACK_CURRENT) hanya untuk tamu tanpa akun; tests/tos-service.test.js menjaga keduanya tetap sama.
--   Klien tidak pernah menulis tabel langsung: hanya lewat RPC security definer. Versi tidak bisa diturunkan.

create table if not exists public.player_tos (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  tos_version int not null check (tos_version >= 1),
  accepted_at timestamptz not null default now()
);
alter table public.player_tos enable row level security;           -- tanpa policy: hanya lewat RPC security definer
revoke all on public.player_tos from public, anon, authenticated;

create or replace function public._tos_current_version() returns int language sql immutable as $$ select 1 $$;
revoke all on function public._tos_current_version() from public, anon, authenticated;

create or replace function public._tos_json(r public.player_tos) returns jsonb
language sql stable as $$
  select jsonb_build_object('ok', true,
    'current',     public._tos_current_version(),
    'accepted',    r.tos_version,
    'accepted_at', r.accepted_at,
    'needs',       r.tos_version is null or r.tos_version < public._tos_current_version())
$$;
revoke all on function public._tos_json(public.player_tos) from public, anon, authenticated;

-- Status persetujuan akun yang login. Belum pernah setuju -> accepted null, needs true.
create or replace function public.tos_status() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_tos;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select * into r from public.player_tos where user_id = v_uid;
  return public._tos_json(r);
end;
$$;
revoke all on function public.tos_status() from public, anon;
grant execute on function public.tos_status() to authenticated;

-- Catat persetujuan. p_version kosong = versi terbaru. Versi di luar 1..terbaru ditolak. Tidak pernah menurunkan versi tersimpan.
create or replace function public.tos_accept(p_version int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v int; r public.player_tos;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  v := coalesce(p_version, public._tos_current_version());
  if v < 1 or v > public._tos_current_version() then
    return jsonb_build_object('ok', false, 'reason', 'versi-tidak-valid');
  end if;
  insert into public.player_tos(user_id, tos_version) values (v_uid, v)
  on conflict (user_id) do update
    set tos_version = greatest(public.player_tos.tos_version, excluded.tos_version),
        accepted_at = case when excluded.tos_version > public.player_tos.tos_version then now() else public.player_tos.accepted_at end;
  select * into r from public.player_tos where user_id = v_uid;
  return public._tos_json(r);
end;
$$;
revoke all on function public.tos_accept(int) from public, anon;
grant execute on function public.tos_accept(int) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611430001_chest_no_timer.sql
-- ---------------------------------------------------------------------------
-- Chest TANPA timer: chest di penyimpanan (stored) langsung bisa dibuka & diambil hadiahnya dalam satu langkah.
--   * chest_collect sekarang menerima status 'stored' (dan 'opening' warisan lama, tanpa menunggu open_ready_at).
--   * Syarat klaim harian (jumlah game), batas penyimpanan 10, hadiah (_chest_roll), idempotensi dompet ('collect:<id>'), stat chests/XP tidak berubah.
--   * chest_start / chest_open_now (timer & percepat gem) tidak dipakai lagi oleh klien; dibiarkan agar tidak merusak klien lama.
-- Terapkan SETELAH 202611420001_tos_acceptance.sql (mendefinisi ulang chest_collect dari 202611400001_chest_power.sql).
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

  update public.player_chest set status = 'collected', collected_at = now() where id = p_id;
  insert into public.player_stats(user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.player_stats
     set chests = chests + 1, xp = xp + v_xp, level = public.level_from_xp(xp + v_xp), updated_at = now()
   where user_id = v_uid;

  return jsonb_build_object('ok', true, 'id', p_id, 'kind', v_c.kind,
           'coins', (v_rw ->> 'coins')::int, 'gems', (v_rw ->> 'gems')::int, 'xp', v_xp, 'power', v_pw,
           'wallet_coins', (v_w ->> 'coins')::bigint, 'wallet_gems', (v_w ->> 'gems')::bigint) || public._chest_json(v_uid);
end;
$$;
revoke all on function public.chest_collect(bigint) from public, anon;
grant execute on function public.chest_collect(bigint) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611440001_hearts_friends.sql
-- ---------------------------------------------------------------------------
-- Hati tahap 2: KIRIM HATI KE TEMAN (server-side) + isi ulang jadi 1 hati / 15 menit. Terapkan SETELAH 202611410001_hearts.sql.
--
--   * 1 hati / hari / teman (hari = tanggal Asia/Jakarta); maksimal 25 teman berbeda per hari (batas harian pengirim).
--   * Penerima langsung dapat +1 hati (otomatis, tanpa klaim); boleh melewati 5 (isi ulang otomatis tetap berhenti di 5).
--   * Pengirim dapat fee 1 Emerald. Bila penerima TIDAK AKTIF >= 30 hari: fee 2 Emerald dan ikon hati teman itu EMAS (gold).
--   * "Aktif terakhir" = last_seen_at (disentuh hearts_get / hearts_friends / hearts_consume); pemain yang belum punya jejak
--     memakai auth.users.last_sign_in_at, lalu created_at.
--   Angka ada di _hg_* (satu tempat). Klien tidak pernah mengirim jumlah/fee.

alter table public.player_hearts add column if not exists last_seen_at timestamptz;

-- Isi ulang otomatis: 1 hati / 15 menit (tahap 1 = 5 menit). Satu-satunya tempat angka ini.
create or replace function public._hearts_regen_secs() returns int language sql immutable as $$ select 900 $$;

create or replace function public._hg_day_limit()  returns int      language sql immutable as $$ select 25 $$;
create or replace function public._hg_fee()        returns int      language sql immutable as $$ select 1 $$;
create or replace function public._hg_fee_gold()   returns int      language sql immutable as $$ select 2 $$;
create or replace function public._hg_dormant()    returns interval language sql immutable as $$ select interval '30 days' $$;
create or replace function public._hg_today()      returns date     language sql stable as $$ select (now() at time zone 'Asia/Jakarta')::date $$;

create table if not exists public.hearts_gifts (
  sender_id   uuid not null references auth.users(id) on delete cascade,
  receiver_id uuid not null references auth.users(id) on delete cascade,
  day         date not null,
  gold        boolean not null default false,
  fee_gems    int not null,
  created_at  timestamptz not null default now(),
  primary key (sender_id, receiver_id, day)
);
create index if not exists hearts_gifts_sender_day on public.hearts_gifts(sender_id, day);
alter table public.hearts_gifts enable row level security;
revoke all on public.hearts_gifts from public, anon, authenticated;

-- Terakhir aktif (tanpa menulis).
create or replace function public._hg_last_active(p_user uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select coalesce(greatest(h.last_seen_at, u.last_sign_in_at), h.last_seen_at, u.last_sign_in_at, u.created_at)
    from auth.users u left join public.player_hearts h on h.user_id = u.id
   where u.id = p_user
$$;
create or replace function public._hg_is_dormant(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public._hg_last_active(p_user) < now() - public._hg_dormant(), false)
$$;

-- Sentuh jejak aktif (maks. 1 tulis / jam per pemain).
create or replace function public._hg_touch(p_user uuid) returns void
language sql security definer set search_path = public as $$
  update public.player_hearts set last_seen_at = now()
   where user_id = p_user and (last_seen_at is null or last_seen_at < now() - interval '1 hour')
$$;
revoke all on function public._hg_day_limit(), public._hg_fee(), public._hg_fee_gold(), public._hg_dormant(), public._hg_today(),
  public._hg_last_active(uuid), public._hg_is_dormant(uuid), public._hg_touch(uuid) from public, anon, authenticated;

-- hearts_get / hearts_consume: sama seperti tahap 1 + sentuh jejak aktif.
create or replace function public.hearts_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.player_hearts;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  perform public._hearts_ensure(v_uid);
  perform public._hg_touch(v_uid);
  select * into r from public.player_hearts where user_id = v_uid;
  return public._hearts_json(r);
end;
$$;
revoke all on function public.hearts_get() from public, anon;
grant execute on function public.hearts_get() to authenticated;

-- Daftar status kirim-hati untuk semua teman: sudah dikirim hari ini? hati emas (penerima tak aktif)?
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
           'gold', public._hg_is_dormant(f.friend_id))), '[]'::jsonb)
    into v_rows
    from public.friendships f
    left join public.hearts_gifts g on g.sender_id = v_uid and g.receiver_id = f.friend_id and g.day = v_day
   where f.user_id = v_uid;
  return jsonb_build_object('ok', true, 'limit', public._hg_day_limit(), 'sent_today', v_n,
                            'fee', public._hg_fee(), 'fee_gold', public._hg_fee_gold(), 'friends', v_rows);
end;
$$;
revoke all on function public.hearts_friends() from public, anon;
grant execute on function public.hearts_friends() to authenticated;

-- Kirim 1 hati ke satu teman. Gagal -> {ok:false, reason: bukan-teman | sudah-dikirim | batas-harian | diri-sendiri}.
create or replace function public.hearts_send(p_friend uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_day date := public._hg_today();
  v_n int; v_gold boolean; v_fee int; r public.player_hearts; v_cur int; v_wallet jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_friend is null or p_friend = v_uid then return jsonb_build_object('ok', false, 'reason', 'diri-sendiri'); end if;
  if not exists (select 1 from public.friendships where user_id = v_uid and friend_id = p_friend) then
    return jsonb_build_object('ok', false, 'reason', 'bukan-teman');
  end if;

  perform pg_advisory_xact_lock(hashtextextended('hearts_send:' || v_uid::text, 0));   -- batas harian tidak bisa dibobol lewat permintaan paralel
  if exists (select 1 from public.hearts_gifts where sender_id = v_uid and receiver_id = p_friend and day = v_day) then
    return jsonb_build_object('ok', false, 'reason', 'sudah-dikirim');
  end if;
  select count(*) into v_n from public.hearts_gifts where sender_id = v_uid and day = v_day;
  if v_n >= public._hg_day_limit() then
    return jsonb_build_object('ok', false, 'reason', 'batas-harian', 'limit', public._hg_day_limit(), 'sent_today', v_n);
  end if;

  v_gold := public._hg_is_dormant(p_friend);
  v_fee  := case when v_gold then public._hg_fee_gold() else public._hg_fee() end;

  -- penerima: +1 hati (normalkan isi ulang dulu supaya hadiah tidak hilang oleh batas 5)
  perform public._hearts_ensure(p_friend);
  select * into r from public.player_hearts where user_id = p_friend for update;
  v_cur := public._hearts_now(r);
  if v_cur >= public._hearts_max() then
    update public.player_hearts set hearts = v_cur + 1, regen_at = now() where user_id = p_friend;
  else
    update public.player_hearts
       set hearts = v_cur + 1, regen_at = r.regen_at + make_interval(secs => (v_cur - r.hearts) * public._hearts_regen_secs())
     where user_id = p_friend;
  end if;

  insert into public.hearts_gifts(sender_id, receiver_id, day, gold, fee_gems) values (v_uid, p_friend, v_day, v_gold, v_fee);
  v_wallet := public._wallet_apply(v_uid, 0, v_fee, 'heart_gift', p_friend::text || ':' || v_day::text);

  return jsonb_build_object('ok', true, 'fee', v_fee, 'gold', v_gold, 'sent_today', v_n + 1,
                            'limit', public._hg_day_limit(), 'gems', v_wallet->'gems');
end;
$$;
revoke all on function public.hearts_send(uuid) from public, anon;
grant execute on function public.hearts_send(uuid) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611450001_look_face.sql
-- ---------------------------------------------------------------------------
-- Wajah (bentuk wajah) dipisah dari mata di builder karakter: look kini boleh membawa face:{id}.
-- Hanya mengubah _appearance_normalize (basis: versi 202611350001_pvp_knight_gear.sql) agar face ikut tersimpan di server
-- dan terbaca pemain lain (room_appearance_get); sebelumnya kunci tak dikenal dibuang saat simpan. Aman diulang (create or replace).
-- Tanpa migrasi ini: klien tetap jalan, tapi pilihan wajah hanya tersimpan lokal dan kembali ke 'classic' saat sinkron dari server.

create or replace function public._appearance_normalize(p_user uuid, p_look jsonb, p_equipped jsonb, p_dye jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c_id constant text := '^[a-z0-9_]{1,24}$';
  v_look jsonb := null; v_part text; v_o jsonb; v_h numeric := 1; v_b numeric := 1; v_body jsonb;
  v_eq jsonb := '{}'::jsonb; v_gd jsonb := '{}'::jsonb; r record; v_slot text;
begin
  if p_look is not null and jsonb_typeof(p_look) <> 'null' then
    if jsonb_typeof(p_look) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if jsonb_typeof(p_look -> 'gender') is distinct from 'string' or (p_look ->> 'gender') not in ('m', 'f') then return public._bad('data-tidak-valid'); end if;
    if jsonb_typeof(p_look -> 'skin') is distinct from 'string' or (p_look ->> 'skin') !~ '^s[1-5]$' then return public._bad('data-tidak-valid'); end if;
    v_look := jsonb_build_object('gender', p_look ->> 'gender', 'skin', p_look ->> 'skin');
    foreach v_part in array array['eyes', 'hair'] loop
      v_o := p_look -> v_part;
      if jsonb_typeof(v_o) is distinct from 'object' or jsonb_typeof(v_o -> 'id') is distinct from 'string' or jsonb_typeof(v_o -> 'dye') is distinct from 'string'
         or (v_o ->> 'id') !~ c_id or (v_o ->> 'dye') !~ c_id then return public._bad('data-tidak-valid'); end if;
      -- wajah/rambut yang ada di katalog (mis. set PVP) hanya boleh dipakai bila dimiliki; yang tidak ada di katalog = dasar penampilan (gratis)
      if exists (select 1 from public.item_catalog c where c.id = 'gear.' || v_part || '.' || (v_o ->> 'id') and c.kind = 'gear')
         and not public._owns_item(p_user, 'gear.' || v_part || '.' || (v_o ->> 'id')) then
        return public._bad('belum-dimiliki', 'gear.' || v_part || '.' || (v_o ->> 'id'));
      end if;
      v_look := v_look || jsonb_build_object(v_part, jsonb_build_object('id', v_o ->> 'id', 'dye', v_o ->> 'dye'));
    end loop;
    v_body := p_look -> 'body';
    if v_body is not null and jsonb_typeof(v_body) = 'object' then
      if jsonb_typeof(v_body -> 'height') = 'number' and (v_body ->> 'height')::numeric > 0 then v_h := (v_body ->> 'height')::numeric; end if;
      if jsonb_typeof(v_body -> 'build')  = 'number' and (v_body ->> 'build')::numeric  > 0 then v_b := (v_body ->> 'build')::numeric; end if;
    end if;
    v_look := v_look || jsonb_build_object('body', jsonb_build_object('height', least(1.1, greatest(0.9, v_h)), 'build', least(1.15, greatest(0.9, v_b))));
    -- wajah (bentuk wajah, terpisah dari mata): OPSIONAL & kosmetik gratis. Tidak ada / bentuk salah = dibuang (klien memakai 'classic'),
    -- BUKAN menolak seluruh look, supaya data lama dan klien lama tetap valid.
    v_o := p_look -> 'face';
    if jsonb_typeof(v_o) = 'object' and jsonb_typeof(v_o -> 'id') = 'string' and (v_o ->> 'id') ~ c_id then
      v_look := v_look || jsonb_build_object('face', jsonb_build_object('id', v_o ->> 'id'));
    end if;
  end if;

  if p_equipped is not null and jsonb_typeof(p_equipped) <> 'null' then
    if jsonb_typeof(p_equipped) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if (select count(*) from jsonb_object_keys(p_equipped)) > 60 then return public._bad('data-tidak-valid'); end if;
    for r in select key, value from jsonb_each(p_equipped) loop
      if jsonb_typeof(r.value) <> 'string' then return public._bad('data-tidak-valid'); end if;
      v_slot := public._item_equip_slot(r.value #>> '{}');
      if v_slot is null or v_slot <> r.key then return public._bad('slot-tidak-cocok', r.value #>> '{}'); end if;
      if not public._owns_item(p_user, r.value #>> '{}') then return public._bad('belum-dimiliki', r.value #>> '{}'); end if;
      v_eq := v_eq || jsonb_build_object(r.key, r.value);
    end loop;
  end if;

  if p_dye is not null and jsonb_typeof(p_dye) <> 'null' then
    if jsonb_typeof(p_dye) <> 'object' then return public._bad('data-tidak-valid'); end if;
    if (select count(*) from jsonb_object_keys(p_dye)) > 120 then return public._bad('data-tidak-valid'); end if;
    for r in select key, value from jsonb_each(p_dye) loop
      if jsonb_typeof(r.value) <> 'string' or (r.value #>> '{}') !~ c_id then return public._bad('data-tidak-valid'); end if;
      if not exists (select 1 from public.item_catalog c where c.id = r.key and c.kind = 'gear') then return public._bad('item-tidak-dikenal', left(r.key, 60)); end if;
      if not public._owns_item(p_user, r.key) then return public._bad('belum-dimiliki', r.key); end if;
      v_gd := v_gd || jsonb_build_object(r.key, r.value);
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'look', v_look, 'equipped', v_eq, 'gear_dye', v_gd);
end;
$$;
revoke all on function public._appearance_normalize(uuid, jsonb, jsonb, jsonb) from public, anon, authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611460001_chest_power_cheap.sql
-- ---------------------------------------------------------------------------
-- Power dari chest dibatasi menurut jenis chest: Kayu hanya Power murah (harga <= 100 koin: Ramuan Ganjil/Genap, Bulu, Perisai Kayu, Rumput),
-- Perak sampai harga <= 200 koin (ditambah Pedang, Fire Charge, TNT, Totem, Apel Emas), Emas & Diamond semua Power (bobot ~ 1/harga seperti sebelumnya).
-- Peluang Power tidak berubah (5% / 12% / 20% / 35%). Mendefinisi ulang _chest_roll dari 202611400001; batas harga ada di v_pmax.

create or replace function public._chest_roll(p_kind text) returns jsonb
language plpgsql volatile as $$
declare v_c int; v_g int := 0; v_x int; v_pc numeric; v_pw text; v_pmax int;
begin
  if p_kind = 'wood' then
    v_c := 50 + floor(random() * 51)::int;  v_x := 10; v_pc := 0.05; v_pmax := 100;
  elsif p_kind = 'silver' then
    v_c := 150 + floor(random() * 101)::int; v_x := 25; v_pc := 0.12; v_pmax := 200;
    if random() < 0.10 then v_g := 1; end if;
  elsif p_kind = 'gold' then
    v_c := 350 + floor(random() * 151)::int; v_x := 60; v_g := 1; v_pc := 0.20;
  elsif p_kind = 'diamond' then
    v_c := 1000 + floor(random() * 401)::int; v_x := 200; v_g := 3; v_pc := 0.35;
  else
    raise exception 'BAD_CHEST_KIND';
  end if;
  if random() < v_pc then   -- undian berbobot 1/harga (perlombaan eksponensial: kunci = -ln(u) * harga, terkecil menang)
    select id into v_pw from public.item_catalog
     where kind = 'powerup' and price_coins is not null and (v_pmax is null or price_coins <= v_pmax)
     order by (-ln(1 - random())) * price_coins limit 1;
  end if;
  return jsonb_build_object('coins', v_c, 'gems', v_g, 'xp', v_x, 'power', v_pw);
end;
$$;
revoke all on function public._chest_roll(text) from public, anon, authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611470001_chest_shop_gems.sql
-- ---------------------------------------------------------------------------
-- Chest di shop HANYA bisa dibeli dengan EMERALD (gem). Menggantikan _chest_shop() dari 202611370001 (sebelumnya Kayu/Perak/Emas dibeli dengan koin).
--   Harga (gem):   Kayu 2 | Perak 5 | Emas 12 | Diamond 25     (kurs shop ~50 koin per gem)
--   Rata-rata hadiah (koin-setara, termasuk Power & gem): Kayu ~82 | Perak ~222 | Emas ~504 | Diamond ~1400 -> Kayu/Perak/Emas sedikit di bawah harga (sink gem),
--   Diamond sedikit di atas (sengaja, hadiah dibesarkan). Ubah angka HANYA di sini + CHESTS di assets/js/pages/shop-page.js (ada tes yang menjaga keduanya sama).
-- chest_buy tidak berubah: sudah memeriksa gem & koin dari _chest_shop() sebelum chest dibuat (kolom coins kini 0 -> tidak pernah memotong koin).
create or replace function public._chest_shop() returns table(kind text, coins int, gems int)
language sql immutable as $$
  select * from (values
    ('wood',     0,  2),
    ('silver',   0,  5),
    ('gold',     0, 12),
    ('diamond',  0, 25)
  ) v(kind, coins, gems)
$$;
revoke all on function public._chest_shop() from public, anon, authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611480001_catalog_resync.sql
-- ---------------------------------------------------------------------------
-- Sinkron ulang katalog SERVER dengan katalog klien (assets/js/item-catalog.js): 183 item, aman dijalankan berulang (upsert).
-- KENAPA: sebagian item baru (mis. Dadu Matrix Epik, 23 Nov) hanya ditambahkan dengan MENGEDIT migrasi lama (202611110002, 202611170001, dst.) lewat
--   tools/wallet/gen-item-seed.js. Database yang migrasi lamanya sudah pernah dijalankan TIDAK ikut berubah -> baris item tidak ada di server ->
--   beli di shop ditolak server dengan "Item tidak tersedia" (reason 'tidak-tersedia'), padahal item tampil di shop (katalog klien).
-- ISI: menyisipkan item yang belum ada dan menyamakan jenis/harga (koin ATAU emerald)/starter/stackable dengan katalog klien (satu-satunya sumber harga);
--   lalu menyamakan gender gear. Tidak menyentuh inventori, dompet, atau data pemain.
-- Setelah item baru ditambah ke item-catalog.js: jalankan ulang file ini (atau buat migrasi baru) -- jangan hanya mengedit migrasi lama.
insert into public.item_catalog(id, kind, price_coins, price_gems, starter, stackable) values
  ('aura.amethyst', 'aura', 15000, null, false, false),
  ('aura.celestial', 'aura', null, 3000, false, false),
  ('aura.dragon', 'aura', null, 1500, false, false),
  ('aura.electric', 'aura', 5000, null, false, false),
  ('aura.emerald', 'aura', 5000, null, false, false),
  ('aura.ender', 'aura', 15000, null, false, false),
  ('aura.flame', 'aura', 2000, null, false, false),
  ('aura.frost', 'aura', 2000, null, false, false),
  ('aura.nature', 'aura', 600, null, false, false),
  ('aura.nether', 'aura', 15000, null, false, false),
  ('aura.ocean', 'aura', 15000, null, false, false),
  ('aura.sculk', 'aura', null, 500, false, false),
  ('aura.shadow', 'aura', null, 500, false, false),
  ('aura.solar', 'aura', null, 500, false, false),
  ('aura.stone', 'aura', 600, null, false, false),
  ('blaze_core', 'powerup', 400, null, false, true),
  ('diamond_sword', 'powerup', 250, null, false, true),
  ('dice.amethyst', 'dice', 30000, null, false, false),
  ('dice.copper', 'dice', 1500, null, false, false),
  ('dice.diamond', 'dice', 30000, null, false, false),
  ('dice.dragon', 'dice', null, 3000, false, false),
  ('dice.emas', 'dice', 9000, null, false, false),
  ('dice.emerald', 'dice', 30000, null, false, false),
  ('dice.ender', 'dice', null, 1500, false, false),
  ('dice.frost', 'dice', null, 600, false, false),
  ('dice.iron', 'dice', 1500, null, false, false),
  ('dice.klasik', 'dice', null, null, true, false),
  ('dice.lapis', 'dice', 9000, null, false, false),
  ('dice.magma', 'dice', null, 600, false, false),
  ('dice.matrix', 'dice', 30000, null, false, false),
  ('dice.netherite', 'dice', null, 1500, false, false),
  ('dice.obsidian', 'dice', 30000, null, false, false),
  ('dice.prismarine', 'dice', null, 600, false, false),
  ('dice.quartz', 'dice', null, 600, false, false),
  ('dice.redstone', 'dice', 30000, null, false, false),
  ('dice.rumput', 'dice', 500, null, false, false),
  ('dice.sculk', 'dice', null, 1500, false, false),
  ('dice.stone', 'dice', 500, null, false, false),
  ('dice.tnt', 'dice', 1500, null, false, false),
  ('dice.void', 'dice', null, 1500, false, false),
  ('dice.wood', 'dice', 500, null, false, false),
  ('dragon_crystal', 'powerup', 800, null, false, true),
  ('feather', 'powerup', 80, null, false, true),
  ('fire_charge', 'powerup', 120, null, false, true),
  ('frame.amethyst', 'frame', 12000, null, false, false),
  ('frame.batusenja', 'frame', null, null, false, false),
  ('frame.batutua', 'frame', null, null, false, false),
  ('frame.bayanganender', 'frame', null, null, false, false),
  ('frame.bintangsafir', 'frame', null, null, false, false),
  ('frame.celestial', 'frame', null, 1500, false, false),
  ('frame.copper', 'frame', 1500, null, false, false),
  ('frame.cosmic', 'frame', null, 2000, false, false),
  ('frame.default', 'frame', null, null, true, false),
  ('frame.diamond', 'frame', 9000, null, false, false),
  ('frame.dragon', 'frame', null, 800, false, false),
  ('frame.emasrubi', 'frame', null, null, false, false),
  ('frame.ender', 'frame', null, 450, false, false),
  ('frame.gold', 'frame', 6000, null, false, false),
  ('frame.hutanzamrud', 'frame', null, null, false, false),
  ('frame.iron', 'frame', 2500, null, false, false),
  ('frame.kristalsafir', 'frame', null, null, false, false),
  ('frame.mahkotarubi', 'frame', null, null, false, false),
  ('frame.nagaapi', 'frame', null, null, false, false),
  ('frame.nether', 'frame', 20000, null, false, false),
  ('frame.peraksayap', 'frame', null, null, false, false),
  ('frame.perunggu', 'frame', null, null, false, false),
  ('frame.phoenix', 'frame', null, 1100, false, false),
  ('frame.rubikerajaan', 'frame', null, null, false, false),
  ('frame.sayapsurgawi', 'frame', null, null, false, false),
  ('frame.stone', 'frame', 500, null, false, false),
  ('frame.storm', 'frame', null, 600, false, false),
  ('frame.tembagaukir', 'frame', null, null, false, false),
  ('frame.zamrudrambat', 'frame', null, null, false, false),
  ('gear.acc.beard', 'gear', 100, null, false, false),
  ('gear.acc.belt', 'gear', 80, null, false, false),
  ('gear.acc.bow', 'gear', 80, null, false, false),
  ('gear.acc.earrings', 'gear', 150, null, false, false),
  ('gear.acc.glasses', 'gear', 120, null, false, false),
  ('gear.acc.gloves', 'gear', 100, null, false, false),
  ('gear.acc.goggles', 'gear', 200, null, false, false),
  ('gear.acc.mustache', 'gear', 80, null, false, false),
  ('gear.acc.necklace', 'gear', 200, null, false, false),
  ('gear.acc.pack', 'gear', 150, null, false, false),
  ('gear.acc.purse', 'gear', 150, null, false, false),
  ('gear.acc.scarf', 'gear', 100, null, false, false),
  ('gear.boots.cloth', 'gear', 60, null, false, false),
  ('gear.boots.flat', 'gear', 80, null, false, false),
  ('gear.boots.knee', 'gear', 150, null, false, false),
  ('gear.boots.mahkota', 'gear', null, null, false, false),
  ('gear.boots.mary', 'gear', null, null, true, false),
  ('gear.boots.none', 'gear', null, null, true, false),
  ('gear.boots.rival', 'gear', null, null, false, false),
  ('gear.boots.sandal', 'gear', 60, null, false, false),
  ('gear.boots.shoes', 'gear', null, null, true, false),
  ('gear.boots.tall', 'gear', 120, null, false, false),
  ('gear.cape.long', 'gear', 400, null, false, false),
  ('gear.cape.mahkota', 'gear', null, null, false, false),
  ('gear.cape.rival', 'gear', null, null, false, false),
  ('gear.cape.short', 'gear', 250, null, false, false),
  ('gear.cape.wings', 'gear', 900, null, false, false),
  ('gear.chest.bodice', 'gear', 300, null, false, false),
  ('gear.chest.leather', 'gear', 350, null, false, false),
  ('gear.chest.mahkota', 'gear', null, null, false, false),
  ('gear.chest.plate', 'gear', 700, null, false, false),
  ('gear.chest.rival', 'gear', null, null, false, false),
  ('gear.chest.valk', 'gear', 800, null, false, false),
  ('gear.eyes.mahkota', 'gear', null, null, false, false),
  ('gear.eyes.rival', 'gear', null, null, false, false),
  ('gear.hair.mahkota', 'gear', null, null, false, false),
  ('gear.hair.rival', 'gear', null, null, false, false),
  ('gear.helm.beret', 'gear', 150, null, false, false),
  ('gear.helm.crown', 'gear', 900, null, false, false),
  ('gear.helm.flowers', 'gear', 250, null, false, false),
  ('gear.helm.knight', 'gear', 400, null, false, false),
  ('gear.helm.mahkota', 'gear', null, null, false, false),
  ('gear.helm.ribbon', 'gear', 150, null, false, false),
  ('gear.helm.rival', 'gear', null, null, false, false),
  ('gear.helm.straw', 'gear', 120, null, false, false),
  ('gear.helm.tiara', 'gear', 600, null, false, false),
  ('gear.helm.wizard', 'gear', 300, null, false, false),
  ('gear.legs.bare', 'gear', null, null, true, false),
  ('gear.legs.formal', 'gear', 250, null, false, false),
  ('gear.legs.lskirt', 'gear', 150, null, false, false),
  ('gear.legs.mahkota', 'gear', null, null, false, false),
  ('gear.legs.pants', 'gear', null, null, true, false),
  ('gear.legs.rival', 'gear', null, null, false, false),
  ('gear.legs.shorts', 'gear', 80, null, false, false),
  ('gear.legs.skirt', 'gear', null, null, true, false),
  ('gear.legs.tights', 'gear', 100, null, false, false),
  ('gear.shoulder.gem', 'gear', 500, null, false, false),
  ('gear.shoulder.leather', 'gear', 200, null, false, false),
  ('gear.shoulder.mahkota', 'gear', null, null, false, false),
  ('gear.shoulder.pad', 'gear', 350, null, false, false),
  ('gear.shoulder.rival', 'gear', null, null, false, false),
  ('gear.shoulder.ruffle', 'gear', 250, null, false, false),
  ('gear.shoulder.spiked', 'gear', 450, null, false, false),
  ('gear.top.blouse', 'gear', null, null, true, false),
  ('gear.top.cardigan', 'gear', 200, null, false, false),
  ('gear.top.coat', 'gear', 400, null, false, false),
  ('gear.top.dress', 'gear', 300, null, false, false),
  ('gear.top.mahkota', 'gear', null, null, false, false),
  ('gear.top.overall', 'gear', 150, null, false, false),
  ('gear.top.rival', 'gear', null, null, false, false),
  ('gear.top.robe', 'gear', 350, null, false, false),
  ('gear.top.sundress', 'gear', 200, null, false, false),
  ('gear.top.tee', 'gear', null, null, true, false),
  ('gear.top.tunic', 'gear', 120, null, false, false),
  ('gear.top.vest', 'gear', 150, null, false, false),
  ('gear.weapon.axe', 'gear', 450, null, false, false),
  ('gear.weapon.mahkota', 'gear', null, null, false, false),
  ('gear.weapon.parasol', 'gear', 200, null, false, false),
  ('gear.weapon.rapier', 'gear', 450, null, false, false),
  ('gear.weapon.rival', 'gear', null, null, false, false),
  ('gear.weapon.staff', 'gear', 350, null, false, false),
  ('gear.weapon.sword', 'gear', 300, null, false, false),
  ('gear.weapon.wand', 'gear', 300, null, false, false),
  ('golden_apple', 'powerup', 200, null, false, true),
  ('grass', 'powerup', 100, null, false, true),
  ('ice_crystal', 'powerup', 250, null, false, true),
  ('nether_star', 'powerup', 1000, null, false, true),
  ('netherite_sword', 'powerup', 450, null, false, true),
  ('pet.arcane_owl', 'pet', 60000, null, false, false),
  ('pet.celestial_kitsune', 'pet', null, 6000, false, false),
  ('pet.copper_golem', 'pet', 9000, null, false, false),
  ('pet.crystal_axolotl', 'pet', 25000, null, false, false),
  ('pet.forest_pup', 'pet', 3000, null, false, false),
  ('pet.inferno_dragon', 'pet', null, 3000, false, false),
  ('pet.storm_wolf', 'pet', null, 1500, false, false),
  ('potion_even', 'powerup', 60, null, false, true),
  ('potion_odd', 'powerup', 60, null, false, true),
  ('skin.alex', 'skin', null, null, true, false),
  ('skin.creeper', 'skin', null, null, true, false),
  ('skin.ender', 'skin', 700, null, false, false),
  ('skin.skeleton', 'skin', 300, null, false, false),
  ('skin.steve', 'skin', null, null, true, false),
  ('skin.zombie', 'skin', null, null, true, false),
  ('sword', 'powerup', 120, null, false, true),
  ('theme.minecraft', 'theme', null, null, true, false),
  ('theme.nether', 'theme', null, null, false, false),
  ('tnt', 'powerup', 150, null, false, true),
  ('totem', 'powerup', 200, null, false, true),
  ('trident', 'powerup', 600, null, false, true),
  ('wooden_shield', 'powerup', 90, null, false, true)
on conflict (id) do update set kind = excluded.kind, price_coins = excluded.price_coins, price_gems = excluded.price_gems,
  starter = excluded.starter, stackable = excluded.stackable;

update public.item_catalog c set gender = v.g
from (values
  ('gear.acc.beard', 'm'),
  ('gear.acc.belt', null),
  ('gear.acc.bow', 'f'),
  ('gear.acc.earrings', 'f'),
  ('gear.acc.glasses', null),
  ('gear.acc.gloves', null),
  ('gear.acc.goggles', null),
  ('gear.acc.mustache', 'm'),
  ('gear.acc.necklace', 'f'),
  ('gear.acc.pack', null),
  ('gear.acc.purse', 'f'),
  ('gear.acc.scarf', null),
  ('gear.boots.cloth', null),
  ('gear.boots.flat', 'f'),
  ('gear.boots.knee', 'f'),
  ('gear.boots.mahkota', null),
  ('gear.boots.mary', 'f'),
  ('gear.boots.none', null),
  ('gear.boots.rival', null),
  ('gear.boots.sandal', null),
  ('gear.boots.shoes', null),
  ('gear.boots.tall', null),
  ('gear.cape.long', null),
  ('gear.cape.mahkota', null),
  ('gear.cape.rival', null),
  ('gear.cape.short', null),
  ('gear.cape.wings', 'f'),
  ('gear.chest.bodice', 'f'),
  ('gear.chest.leather', null),
  ('gear.chest.mahkota', null),
  ('gear.chest.plate', null),
  ('gear.chest.rival', null),
  ('gear.chest.valk', 'f'),
  ('gear.eyes.mahkota', null),
  ('gear.eyes.rival', null),
  ('gear.hair.mahkota', null),
  ('gear.hair.rival', null),
  ('gear.helm.beret', 'f'),
  ('gear.helm.crown', null),
  ('gear.helm.flowers', 'f'),
  ('gear.helm.knight', null),
  ('gear.helm.mahkota', null),
  ('gear.helm.ribbon', 'f'),
  ('gear.helm.rival', null),
  ('gear.helm.straw', null),
  ('gear.helm.tiara', 'f'),
  ('gear.helm.wizard', null),
  ('gear.legs.bare', null),
  ('gear.legs.formal', 'm'),
  ('gear.legs.lskirt', 'f'),
  ('gear.legs.mahkota', null),
  ('gear.legs.pants', null),
  ('gear.legs.rival', null),
  ('gear.legs.shorts', null),
  ('gear.legs.skirt', 'f'),
  ('gear.legs.tights', 'f'),
  ('gear.shoulder.gem', 'f'),
  ('gear.shoulder.leather', null),
  ('gear.shoulder.mahkota', null),
  ('gear.shoulder.pad', null),
  ('gear.shoulder.rival', null),
  ('gear.shoulder.ruffle', 'f'),
  ('gear.shoulder.spiked', 'm'),
  ('gear.top.blouse', 'f'),
  ('gear.top.cardigan', 'f'),
  ('gear.top.coat', 'm'),
  ('gear.top.dress', 'f'),
  ('gear.top.mahkota', null),
  ('gear.top.overall', null),
  ('gear.top.rival', null),
  ('gear.top.robe', null),
  ('gear.top.sundress', 'f'),
  ('gear.top.tee', null),
  ('gear.top.tunic', null),
  ('gear.top.vest', null),
  ('gear.weapon.axe', 'm'),
  ('gear.weapon.mahkota', null),
  ('gear.weapon.parasol', 'f'),
  ('gear.weapon.rapier', 'f'),
  ('gear.weapon.rival', null),
  ('gear.weapon.staff', null),
  ('gear.weapon.sword', null),
  ('gear.weapon.wand', 'f')
) as v(id, g)
where c.id = v.id;


-- ---------------------------------------------------------------------------
-- >>> 202611490001_tambang_world.sql
-- ---------------------------------------------------------------------------
-- ============================================================================
-- TAMBANG (Dragon Roll Mining World) — skema + RPC server, Supabase / Postgres.
-- Terapkan SETELAH 202611110001_wallet_b1.sql (memakai public._wallet_apply).
-- Idempoten: aman dijalankan ulang (create if not exists / create or replace).
--
-- Prinsip (sama dengan dompet B1):
--   * Klien TIDAK pernah mengirim nominal/jumlah barang. Semua angka dihitung di server.
--   * Tabel tidak bisa diakses langsung (RLS aktif + revoke); klien hanya lewat RPC (authenticated).
--   * Setiap perubahan Koin/Emerald lewat public._wallet_apply -> tercatat di wallet_ledger, anti-dobel.
--   * Angka ekonomi = salinan tambang-data.js (mode lokal). Ubah di public._tb_cfg() SAJA bila mau menyeimbangkan.
-- ============================================================================

-- ============ 1. Konfigurasi ekonomi (satu tempat) ============
-- Array bergaya JSON; indeks = level / nomor tambang (indeks 0 = placeholder).
create or replace function public._tb_cfg() returns jsonb
language sql immutable as $$
  select jsonb_build_object(
    'start_coins', 250,            -- hadiah awal sekali (mirip pratinjau lokal 1250 = 1000 dompet + 250). 0 untuk mematikan
    'start_gems',  12,
    'base',    jsonb_build_array(0,0.8,1.2,2,3.2,4.8,7.2),            -- ore/jam dasar per tambang
    'unlock',  jsonb_build_array(0,500,2000,6000,15000,40000,100000),   -- biaya buka tambang (Koin)
    'smult',   jsonb_build_array(0,1,1.25,1.5,1.75,2),                  -- pengali level kecepatan
    'cap',     jsonb_build_array(0,15,20,25,30,40),                     -- kapasitas peti tambang per level
    'upc_speed', jsonb_build_array(0,0,400,1000,2500,6000),
    'upc_cap',   jsonb_build_array(0,0,300,800,2000,5000),
    'upf',     jsonb_build_array(0,1,1.5,2,2.5,3,3.5),                  -- pengali biaya per nomor tambang
    'bcost',   jsonb_build_array(0,150,200,300,450,650,900),            -- biaya boost (Koin)
    'mgr',     jsonb_build_array(0,1,2,3,5,8),                          -- biaya Manager (Emerald)
    'boost_mult', 2, 'boost_secs', 14400, 'boost_daily', 4,
    'work_secs', 1800, 'rest_secs', 600, 'rest_mgr_secs', 300,          -- kerja 30 mnt, istirahat 10 mnt (5 mnt dgn Manager)
    'mix', jsonb_build_object(
      '1', jsonb_build_object('copper',1),
      '2', jsonb_build_object('coal',0.5,'iron',0.5),
      '3', jsonb_build_object('lapis',0.5,'amethyst',0.5),
      '4', jsonb_build_object('gold',0.6,'lapis',0.4),
      '5', jsonb_build_object('diamond',0.4,'gold',0.3,'amethyst',0.3)),
    'gems', jsonb_build_array('lapis','amethyst','diamond'),            -- permata: tidak dilebur, langsung jadi barang
    'lift_cap',     jsonb_build_array(0,20,35,60,100,160),
    'lift_cap_cost',jsonb_build_array(0,0,800,2200,6000,15000),
    'lift_spd',     jsonb_build_array(0,1,1.4,1.9),
    'lift_spd_cost',jsonb_build_array(0,0,1500,5000),
    'sweep_secs', 15,
    'g_cap',      jsonb_build_array(0,60,120,250,500,1000),             -- kapasitas Gudang
    'g_cap_cost', jsonb_build_array(0,0,600,1800,5000,14000),
    'g_off',      jsonb_build_array(0,2,3),                             -- jam akumulasi offline
    'g_off_cost', jsonb_build_array(0,0,3000),
    'keep_wood', 10, 'keep_coal', 5,                                    -- cadangan bahan bakar: tidak ikut diklaim
    'forest_max', 3, 'forest_hire', jsonb_build_array(0,600,1500,4000), 'chop_secs', 12, 'wood_per_tree', 4,
    'furn_max', 3, 'furn_cost', jsonb_build_array(0,0,3000,9000), 'smelt_secs', 6,
    'fuel_wood', 2, 'fuel_coal', 4,
    'recipes', jsonb_build_object(                                      -- ore -> batangan : bahan bakar per batang
      'copper', jsonb_build_object('fuel',1), 'iron', jsonb_build_object('fuel',1), 'gold', jsonb_build_object('fuel',2)),
    'drop', jsonb_build_object(                                         -- gacha tiap ore tiba di Gudang
      'coin_p',0.06,'coin_max',5,'gem_p',0.015,'gem_max',2,'power_p',0.008,'power_max',1),
    'powers', jsonb_build_array('sword','feather','tnt','totem','potion_odd','potion_even','grass','diamond_sword',
      'netherite_sword','wooden_shield','golden_apple','fire_charge','ice_crystal','blaze_core','trident','dragon_crystal','nether_star'),
    'sell', jsonb_build_object(
      'goods', jsonb_build_object('copper',20,'iron',30,'lapis',80,'gold',120,'amethyst',150,'diamond',400),
      'ore',   jsonb_build_object('copper',5,'iron',7,'lapis',20,'gold',30,'amethyst',25,'diamond',60,'coal',3),
      'wood',  jsonb_build_object('wood',1))
  );
$$;

-- ============ 2. Tabel ============
create table if not exists public.tambang_player (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  t0          timestamptz not null default now(),       -- patokan siklus kerja/istirahat global (penebang & tukang bakar)
  lift_cap    smallint not null default 1 check (lift_cap between 1 and 5),
  lift_spd    smallint not null default 1 check (lift_spd between 1 and 3),
  g_cap       smallint not null default 1 check (g_cap between 1 and 5),
  g_off       smallint not null default 1 check (g_off between 1 and 2),
  furn        smallint not null default 0 check (furn between 0 and 3),
  forest_workers smallint not null default 0 check (forest_workers between 0 and 3),
  store       jsonb not null default '{"ore":{},"goods":{},"wood":0}',   -- isi Gudang
  bag         jsonb not null default '{"ore":{},"goods":{},"wood":0}',   -- Inventori pemain
  transit     jsonb,                                    -- muatan lift yang sedang jalan {mine,ores,n}
  sweep_n     bigint not null default 0,                -- penghitung perjalanan lift (kunci anti-dobel)
  sell_n      bigint not null default 0,
  swi         smallint not null default 0,              -- tambang berikut yang disapu lift
  last_sweep  timestamptz not null default now(),
  last_work   timestamptz not null default now(),       -- terakhir penebang/tukang bakar diselesaikan
  drop_day    date not null default current_date,
  drop_coin   smallint not null default 0,
  drop_gem    smallint not null default 0,
  drop_power  smallint not null default 0,
  powers      jsonb not null default '{}',
  claim_total bigint not null default 0,                -- statistik saja; TIDAK ada batas harian
  seen        timestamptz not null default now(),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.tambang_mine (
  user_id     uuid not null references auth.users(id) on delete cascade,
  slot        smallint not null check (slot between 1 and 5),
  speed_lv    smallint not null default 1 check (speed_lv between 1 and 5),
  cap_lv      smallint not null default 1 check (cap_lv between 1 and 5),
  mgr         boolean  not null default false,
  stock       numeric  not null default 0 check (stock >= 0),
  at          timestamptz not null default now(),       -- stock berlaku pada waktu ini
  t0          timestamptz not null default now(),       -- patokan siklus kerja/istirahat
  boost_until timestamptz,
  boost_day   date,
  boost_n     smallint not null default 0,
  primary key (user_id, slot)
);

create table if not exists public.tambang_event (       -- jejak audit ringan (bukan sumber kebenaran saldo)
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  kind       text not null check (char_length(kind) between 1 and 30),
  detail     jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index if not exists tambang_event_user_idx on public.tambang_event (user_id, id desc);

alter table public.tambang_player enable row level security;
alter table public.tambang_mine   enable row level security;
alter table public.tambang_event  enable row level security;
revoke all on public.tambang_player, public.tambang_mine, public.tambang_event from anon, authenticated;

-- ============ 3. Fungsi internal (TIDAK bisa dipanggil klien) ============
create or replace function public._tb_day() returns date
language sql stable as $$ select (now() at time zone 'Asia/Jakarta')::date $$;

-- ambil elemen array cfg (indeks 0-based) sebagai numeric
create or replace function public._tb_n(p_key text, p_i int) returns numeric
language sql immutable as $$ select (public._tb_cfg() -> p_key ->> p_i)::numeric $$;

create or replace function public._tb_bag_total(b jsonb) returns bigint
language sql immutable as $$
  select coalesce((select sum(v::bigint) from jsonb_each_text(b->'ore')   as x(k,v)),0)
       + coalesce((select sum(v::bigint) from jsonb_each_text(b->'goods') as x(k,v)),0)
       + coalesce((b->>'wood')::bigint,0)
$$;

-- tambah/kurangi 1 item di tas: grp 'ore'|'goods'; item 'wood' lewat grp 'wood'
create or replace function public._tb_bag_add(b jsonb, p_grp text, p_item text, p_n bigint) returns jsonb
language plpgsql immutable as $$
declare cur bigint;
begin
  if p_grp = 'wood' then
    return jsonb_set(b, '{wood}', to_jsonb(coalesce((b->>'wood')::bigint,0) + p_n));
  end if;
  cur := coalesce((b->p_grp->>p_item)::bigint, 0);
  return jsonb_set(b, array[p_grp, p_item], to_jsonb(cur + p_n), true);
end $$;

create or replace function public._tb_bag_get(b jsonb, p_grp text, p_item text) returns bigint
language sql immutable as $$
  select case when p_grp = 'wood' then coalesce((b->>'wood')::bigint,0)
              else coalesce((b->p_grp->>p_item)::bigint,0) end
$$;

-- detik KERJA antara a dan b untuk siklus (t0, W kerja, C total)
create or replace function public._tb_worked_to(p_t0 timestamptz, p_x timestamptz, w numeric, c numeric) returns numeric
language sql immutable as $$
  select floor(d / c) * w + least(w, d - floor(d / c) * c)
  from (select greatest(0, extract(epoch from (p_x - p_t0))) as d) q
$$;

create or replace function public._tb_worked(p_t0 timestamptz, p_a timestamptz, p_b timestamptz, p_mgr boolean) returns numeric
language sql immutable as $$
  with k as (select (public._tb_cfg()->>'work_secs')::numeric w,
                    (public._tb_cfg()->>'work_secs')::numeric + (case when p_mgr then (public._tb_cfg()->>'rest_mgr_secs')::numeric
                                                                     else (public._tb_cfg()->>'rest_secs')::numeric end) c)
  select greatest(0, public._tb_worked_to(p_t0, p_b, k.w, k.c) - public._tb_worked_to(p_t0, p_a, k.w, k.c)) from k
$$;

-- stok tambang pada waktu p_now (dibatasi kapasitas), termasuk bonus boost
create or replace function public._tb_stock(m public.tambang_mine, p_now timestamptz) returns numeric
language plpgsql stable as $$
declare
  cfg jsonb := public._tb_cfg();
  rate numeric := (cfg->'base'->>m.slot)::numeric * (cfg->'smult'->>m.speed_lv)::numeric;
  cap  numeric := (cfg->'cap'->>m.cap_lv)::numeric;
  w numeric; wb numeric := 0;
begin
  w := public._tb_worked(m.t0, m.at, p_now, m.mgr);
  if m.boost_until is not null and m.boost_until > m.at then
    wb := public._tb_worked(m.t0, m.at, least(m.boost_until, p_now), m.mgr);
  end if;
  return least(cap, m.stock + rate * (w + wb * ((cfg->>'boost_mult')::numeric - 1)) / 3600.0);
end $$;

-- bagi n ore menurut bobot (sisa terbesar) -> jsonb {ore: jumlah}
create or replace function public._tb_alloc(p_n int, p_mix jsonb) returns jsonb
language plpgsql immutable as $$
declare
  out jsonb := '{}'; k text; x numeric; f int; used int := 0; rem record; j int := 0; cnt int;
begin
  for k, x in select key, value::numeric * p_n from jsonb_each_text(p_mix) loop
    f := floor(x); out := out || jsonb_build_object(k, f); used := used + f;
  end loop;
  cnt := (select count(*) from jsonb_object_keys(p_mix));
  while used < p_n loop
    select key into k from (
      select key, (value::numeric * p_n) - floor(value::numeric * p_n) as fr
      from jsonb_each_text(p_mix) order by fr desc, key offset (j % cnt) limit 1) s;
    out := jsonb_set(out, array[k], to_jsonb((out->>k)::int + 1));
    used := used + 1; j := j + 1;
  end loop;
  return out;
end $$;

create or replace function public._tb_ensure(p_user uuid) returns public.tambang_player
language plpgsql security definer set search_path = public as $$
declare p public.tambang_player; cfg jsonb := public._tb_cfg(); sc bigint := (cfg->>'start_coins')::bigint; sg bigint := (cfg->>'start_gems')::bigint;
begin
  if p_user is null then raise exception 'AUTH_REQUIRED'; end if;
  insert into public.tambang_player(user_id) values (p_user) on conflict (user_id) do nothing;
  select * into p from public.tambang_player where user_id = p_user for update;   -- kunci: tidak ada balapan antar-RPC
  perform public._wallet_ensure(p_user);                                  -- saldo awal dompet standar (1000 Koin)
  if sc > 0 or sg > 0 then perform public._wallet_apply(p_user, sc, sg, 'tb_start', 'start'); end if;   -- idempoten (ledger unik)
  return p;
end $$;

create or replace function public._tb_log(p_user uuid, p_kind text, p_detail jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.tambang_event(user_id, kind, detail) values (p_user, p_kind, coalesce(p_detail,'{}'));
$$;

revoke all on function public._tb_cfg(), public._tb_day(), public._tb_n(text,int), public._tb_bag_total(jsonb),
  public._tb_bag_add(jsonb,text,text,bigint), public._tb_bag_get(jsonb,text,text),
  public._tb_worked_to(timestamptz,timestamptz,numeric,numeric), public._tb_worked(timestamptz,timestamptz,timestamptz,boolean),
  public._tb_stock(public.tambang_mine,timestamptz), public._tb_alloc(int,jsonb),
  public._tb_ensure(uuid), public._tb_log(uuid,text,jsonb) from public, anon, authenticated;

-- JSON keadaan lengkap untuk klien
create or replace function public._tb_state(p_user uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  p public.tambang_player; cfg jsonb := public._tb_cfg(); w public.player_wallet; ms jsonb; today date := public._tb_day();
begin
  select * into p from public.tambang_player where user_id = p_user;
  select * into w from public.player_wallet where user_id = p_user;
  select coalesce(jsonb_agg(jsonb_build_object(
      'slot', m.slot, 'speed_lv', m.speed_lv, 'cap_lv', m.cap_lv, 'mgr', m.mgr,
      'stock', public._tb_stock(m, now()), 'cap', (cfg->'cap'->>m.cap_lv)::numeric,
      'boost_left_secs', greatest(0, ceil(extract(epoch from (coalesce(m.boost_until, now()) - now())))),
      'boost_left_today', (cfg->>'boost_daily')::int - (case when m.boost_day = today then m.boost_n else 0 end),
      't0', m.t0) order by m.slot), '[]')
    into ms from public.tambang_mine m where m.user_id = p_user;
  return jsonb_build_object('ok', true, 'now', now(),
    'coins', coalesce(w.coins,0), 'gems', coalesce(w.gems,0), 'mines', ms,
    'lift', jsonb_build_object('cap_lv', p.lift_cap, 'spd_lv', p.lift_spd,
      'cap', (cfg->'lift_cap'->>p.lift_cap)::int, 'spd', (cfg->'lift_spd'->>p.lift_spd)::numeric,
      'transit', p.transit),
    'gudang', jsonb_build_object('cap_lv', p.g_cap, 'cap', (cfg->'g_cap'->>p.g_cap)::int, 'used', public._tb_bag_total(p.store),
      'off_lv', p.g_off, 'off_h', (cfg->'g_off'->>p.g_off)::int),
    'store', p.store, 'bag', p.bag, 'furn', p.furn, 'forest_workers', p.forest_workers,
    'drops', jsonb_build_object('day', p.drop_day, 'coin', case when p.drop_day = today then p.drop_coin else 0 end,
      'gem', case when p.drop_day = today then p.drop_gem else 0 end, 'power', case when p.drop_day = today then p.drop_power else 0 end),
    'powers', p.powers, 't0', p.t0);
end $$;
revoke all on function public._tb_state(uuid) from public, anon, authenticated;

-- ============ 4. RPC untuk klien (authenticated) ============
-- Semua RPC: {ok:true,...,state} atau {ok:false, reason:'...'}  (reason sama dengan mode lokal)

create or replace function public.tambang_get() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player;
begin
  p := public._tb_ensure(uid);
  update public.tambang_player set seen = now() where user_id = uid;
  return public._tb_state(uid);
end $$;

create or replace function public.tambang_unlock(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; cost bigint;
begin
  p := public._tb_ensure(uid);
  if p_slot not between 1 and 5 then return jsonb_build_object('ok', false, 'reason', 'tambang-tidak-ada'); end if;
  if exists (select 1 from public.tambang_mine where user_id = uid and slot = p_slot) then return jsonb_build_object('ok', false, 'reason', 'sudah-dibuka'); end if;
  if p_slot > 1 and not exists (select 1 from public.tambang_mine where user_id = uid and slot = p_slot - 1) then
    return jsonb_build_object('ok', false, 'reason', 'buka-berurutan'); end if;
  cost := public._tb_n('unlock', p_slot);
  begin
    perform public._wallet_apply(uid, -cost, 0, 'tb_unlock', 'm' || p_slot);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if; raise;
  end;
  insert into public.tambang_mine(user_id, slot) values (uid, p_slot);
  perform public._tb_log(uid, 'unlock', jsonb_build_object('slot', p_slot, 'cost', cost));
  return public._tb_state(uid);
end $$;

-- kind: 'speed' | 'cap'
create or replace function public.tambang_upgrade(p_slot int, p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; m public.tambang_mine; lv int; cost bigint; st numeric;
begin
  p := public._tb_ensure(uid);
  if p_kind not in ('speed','cap') then return jsonb_build_object('ok', false, 'reason', 'jenis-salah'); end if;
  select * into m from public.tambang_mine where user_id = uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  lv := case when p_kind = 'speed' then m.speed_lv else m.cap_lv end;
  if lv >= 5 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
  cost := round(public._tb_n('upc_' || p_kind, lv + 1) * public._tb_n('upf', p_slot));
  begin
    perform public._wallet_apply(uid, -cost, 0, 'tb_up_' || p_kind, p_slot || '-' || (lv + 1));
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if; raise;
  end;
  st := public._tb_stock(m, now());                      -- kunci stok sebelum laju berubah
  update public.tambang_mine set stock = st, at = now(),
    speed_lv = speed_lv + (case when p_kind = 'speed' then 1 else 0 end),
    cap_lv   = cap_lv   + (case when p_kind = 'cap'   then 1 else 0 end)
  where user_id = uid and slot = p_slot;
  return public._tb_state(uid);
end $$;

create or replace function public.tambang_manager(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; m public.tambang_mine; cost bigint; st numeric;
begin
  p := public._tb_ensure(uid);
  select * into m from public.tambang_mine where user_id = uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  if m.mgr then return jsonb_build_object('ok', false, 'reason', 'sudah-dibuka'); end if;
  cost := public._tb_n('mgr', p_slot);
  begin
    perform public._wallet_apply(uid, 0, -cost, 'tb_mgr', 'm' || p_slot);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_GEMS' then return jsonb_build_object('ok', false, 'reason', 'emerald-kurang'); end if; raise;
  end;
  st := public._tb_stock(m, now());
  update public.tambang_mine set stock = st, at = now(), t0 = now(), mgr = true where user_id = uid and slot = p_slot;
  return public._tb_state(uid);
end $$;

create or replace function public.tambang_boost(p_slot int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; m public.tambang_mine; cfg jsonb := public._tb_cfg(); today date := public._tb_day(); n int; cost bigint; st numeric;
begin
  p := public._tb_ensure(uid);
  select * into m from public.tambang_mine where user_id = uid and slot = p_slot for update;
  if not found then return jsonb_build_object('ok', false, 'reason', 'terkunci'); end if;
  if not m.mgr then return jsonb_build_object('ok', false, 'reason', 'perlu-manager'); end if;
  if m.boost_until is not null and m.boost_until > now() then return jsonb_build_object('ok', false, 'reason', 'boost-aktif'); end if;
  n := case when m.boost_day = today then m.boost_n else 0 end;
  if n >= (cfg->>'boost_daily')::int then return jsonb_build_object('ok', false, 'reason', 'batas-harian'); end if;
  cost := public._tb_n('bcost', p_slot);
  begin
    perform public._wallet_apply(uid, -cost, 0, 'tb_boost', p_slot || '-' || (extract(epoch from clock_timestamp()) * 1000000)::bigint);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if; raise;
  end;
  st := public._tb_stock(m, now());
  update public.tambang_mine set stock = st, at = now(),
    boost_until = now() + make_interval(secs => (cfg->>'boost_secs')::int), boost_day = today, boost_n = n + 1
  where user_id = uid and slot = p_slot;
  return public._tb_state(uid);
end $$;

-- kind: 'cap' | 'spd'
create or replace function public.tambang_lift_upgrade(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; lv int; cost bigint;
begin
  p := public._tb_ensure(uid);
  if p_kind = 'cap' then
    if p.lift_cap >= 5 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
    lv := p.lift_cap + 1; cost := public._tb_n('lift_cap_cost', lv);
  elsif p_kind = 'spd' then
    if p.lift_spd >= 3 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
    lv := p.lift_spd + 1; cost := public._tb_n('lift_spd_cost', lv);
  else return jsonb_build_object('ok', false, 'reason', 'jenis-salah'); end if;
  begin
    perform public._wallet_apply(uid, -cost, 0, 'tb_lift_' || p_kind, lv::text);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if; raise;
  end;
  if p_kind = 'cap' then update public.tambang_player set lift_cap = lv, updated_at = now() where user_id = uid;
  else update public.tambang_player set lift_spd = lv, updated_at = now() where user_id = uid; end if;
  return public._tb_state(uid);
end $$;

-- kind: 'cap' (kapasitas peti Gudang) | 'off' (jam akumulasi offline). TIDAK ada batas klaim harian.
create or replace function public.tambang_gudang_upgrade(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; lv int; cost bigint;
begin
  p := public._tb_ensure(uid);
  if p_kind = 'cap' then
    if p.g_cap >= 5 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
    lv := p.g_cap + 1; cost := public._tb_n('g_cap_cost', lv);
  elsif p_kind = 'off' then
    if p.g_off >= 2 then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
    lv := p.g_off + 1; cost := public._tb_n('g_off_cost', lv);
  else return jsonb_build_object('ok', false, 'reason', 'jenis-salah'); end if;
  begin
    perform public._wallet_apply(uid, -cost, 0, 'tb_g_' || p_kind, lv::text);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if; raise;
  end;
  if p_kind = 'cap' then update public.tambang_player set g_cap = lv, updated_at = now() where user_id = uid;
  else update public.tambang_player set g_off = lv, updated_at = now() where user_id = uid; end if;
  return public._tb_state(uid);
end $$;

-- Furnace / penebang: beli sekali per level (kind 'furn' | 'forest')
create or replace function public.tambang_hire(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); lv int; cost bigint;
begin
  p := public._tb_ensure(uid);
  if p_kind = 'furn' then
    if p.furn >= (cfg->>'furn_max')::int then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
    lv := p.furn + 1; cost := public._tb_n('furn_cost', lv);
  elsif p_kind = 'forest' then
    if p.forest_workers >= (cfg->>'forest_max')::int then return jsonb_build_object('ok', false, 'reason', 'level-maks'); end if;
    lv := p.forest_workers + 1; cost := public._tb_n('forest_hire', lv);
  else return jsonb_build_object('ok', false, 'reason', 'jenis-salah'); end if;
  begin
    perform public._wallet_apply(uid, -cost, 0, 'tb_hire_' || p_kind, lv::text);
  exception when others then
    if sqlerrm = 'INSUFFICIENT_COINS' then return jsonb_build_object('ok', false, 'reason', 'saldo-kurang'); end if; raise;
  end;
  if p_kind = 'furn' then update public.tambang_player set furn = lv, last_work = case when furn = 0 then now() else last_work end, updated_at = now() where user_id = uid;
  else update public.tambang_player set forest_workers = lv, last_work = case when forest_workers = 0 then now() else last_work end, updated_at = now() where user_id = uid; end if;
  return public._tb_state(uid);
end $$;

-- Satu perjalanan lift: tambang -> Gudang (+ gacha). Klien memanggil ~tiap 15 dtk dan sekali saat online lagi
-- (kejar offline dibatasi g_off jam). Server menolak bila terlalu cepat (rate-limit), jadi spam tidak menambah hasil.
create or replace function public.tambang_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); now_ts timestamptz := now();
  trips int; offmax int; done int := 0; free bigint; ids int[]; i int; k int; j int; m public.tambang_mine; have int; n int; got jsonb;
  mix jsonb; item text; q int; dc int; dg int; coin_got bigint := 0; gem_got bigint := 0; powers_got text[] := '{}'; today date := public._tb_day();
  pw text; c bigint; total_ore int := 0; spd numeric; interval_s numeric; gcapv int; v_store jsonb; pws jsonb; err text; last_sw timestamptz;
begin
  p := public._tb_ensure(uid);
  spd := (cfg->'lift_spd'->>p.lift_spd)::numeric;                         -- lift lebih cepat -> interval lebih pendek
  interval_s := greatest(3, (cfg->>'sweep_secs')::numeric / spd);
  offmax := (cfg->'g_off'->>p.g_off)::int * 3600;
  trips := least(floor(extract(epoch from (now_ts - p.last_sweep)) / interval_s)::int,
                 floor(offmax / interval_s)::int, 2000);
  if trips < 1 then return public._tb_state(uid); end if;                 -- belum waktunya
  v_store := p.store; pws := p.powers; gcapv := (cfg->'g_cap'->>p.g_cap)::int;
  if p.drop_day <> today then p.drop_day := today; p.drop_coin := 0; p.drop_gem := 0; p.drop_power := 0; end if;
  select array_agg(slot order by slot) into ids from public.tambang_mine where user_id = uid;
  if ids is null then update public.tambang_player set last_sweep = now_ts where user_id = uid; return public._tb_state(uid); end if;

  while done < trips loop
    free := gcapv - public._tb_bag_total(v_store);
    exit when free < 1;
    -- pilih tambang berstok berikutnya (round-robin mulai p.swi)
    n := 0; i := null;
    for j in 0 .. array_length(ids,1) - 1 loop
      k := ids[((coalesce((select array_position(ids, x) from unnest(ids) x where x >= p.swi order by x limit 1), 1) - 1 + j) % array_length(ids,1)) + 1];
      select * into m from public.tambang_mine where user_id = uid and slot = k for update;
      have := floor(public._tb_stock(m, now_ts))::int;
      if have >= 1 then i := k; n := least(have, (cfg->'lift_cap'->>p.lift_cap)::int, free::int); exit; end if;
    end loop;
    exit when i is null;
    update public.tambang_mine set stock = public._tb_stock(m, now_ts) - n, at = now_ts where user_id = uid and slot = i;
    got := public._tb_alloc(n, cfg->'mix'->(i::text));
    for item, q in select key, value::int from jsonb_each_text(got) loop
      v_store := public._tb_bag_add(v_store, case when cfg->'gems' ? item then 'goods' else 'ore' end, item, q);
    end loop;
    total_ore := total_ore + n; p.swi := i + 1; p.sweep_n := p.sweep_n + 1; done := done + 1;
    -- gacha: peluang kecil per ore, dibatasi per hari (Asia/Jakarta)
    dc := 0; dg := 0;
    for k in 1 .. n loop
      if p.drop_coin < (cfg->'drop'->>'coin_max')::int and random() < (cfg->'drop'->>'coin_p')::numeric then
        c := round((40 + random() * 60) * (1 + i * 0.6)); coin_got := coin_got + c; p.drop_coin := p.drop_coin + 1; end if;
      if p.drop_gem < (cfg->'drop'->>'gem_max')::int and random() < (cfg->'drop'->>'gem_p')::numeric then
        gem_got := gem_got + 1 + (case when random() < 0.3 then 1 else 0 end); p.drop_gem := p.drop_gem + 1; end if;
      if p.drop_power < (cfg->'drop'->>'power_max')::int and random() < (cfg->'drop'->>'power_p')::numeric then
        pw := cfg->'powers'->>floor(random() * jsonb_array_length(cfg->'powers'))::int;
        powers_got := powers_got || pw; p.drop_power := p.drop_power + 1;
        pws := jsonb_set(pws, array[pw], to_jsonb(coalesce((pws->>pw)::int, 0) + 1), true); end if;
    end loop;
  end loop;

  if coin_got > 0 or gem_got > 0 then
    perform public._wallet_apply(uid, coin_got, gem_got, 'tb_drop', 's' || p.sweep_n);   -- ref unik per perjalanan
  end if;
  update public.tambang_player set store = v_store, powers = pws, swi = p.swi, sweep_n = p.sweep_n,
    drop_day = p.drop_day, drop_coin = p.drop_coin, drop_gem = p.drop_gem, drop_power = p.drop_power,
    last_sweep = case when done < trips then now_ts else p.last_sweep + make_interval(secs => done * interval_s) end,
    updated_at = now_ts
  where user_id = uid;
  return public._tb_state(uid) || jsonb_build_object('swept', jsonb_build_object('trips', done, 'ore', total_ore,
    'drop_coin', coin_got, 'drop_gem', gem_got, 'drop_power', to_jsonb(powers_got)));
end $$;

-- Penebang + tukang bakar (hitungan waktu, termasuk offline). Kerja 30 mnt / istirahat 10 mnt (rasio kerja 0.75 dipakai sbg hampiran).
create or replace function public.tambang_work() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); now_ts timestamptz := now();
  duty numeric := (cfg->>'work_secs')::numeric / ((cfg->>'work_secs')::numeric + (cfg->>'rest_secs')::numeric);
  el numeric; offmax numeric; chops int; smelts int; v_store jsonb; free bigint; w int := 0; sm int := 0; rid text; fuel int; need int; uw int; uc int; cnt int;
begin
  p := public._tb_ensure(uid);
  offmax := (cfg->'g_off'->>p.g_off)::int * 3600;
  el := least(extract(epoch from (now_ts - p.last_work)), offmax) * duty;
  v_store := p.store;
  if p.forest_workers > 0 then
    chops := floor(el / (cfg->>'chop_secs')::numeric)::int * p.forest_workers;
    free := (cfg->'g_cap'->>p.g_cap)::int - public._tb_bag_total(v_store);
    w := least(chops * (cfg->>'wood_per_tree')::int, greatest(0, free))::int;
    if w > 0 then v_store := public._tb_bag_add(v_store, 'wood', 'wood', w); end if;
  end if;
  if p.furn > 0 then
    smelts := least(floor(el / (cfg->>'smelt_secs')::numeric)::int * p.furn, 5000);
    while smelts > 0 loop
      cnt := 0;
      for rid in select key from jsonb_each(cfg->'recipes') order by key loop
        fuel := (cfg->'recipes'->rid->>'fuel')::int;
        continue when public._tb_bag_get(v_store,'ore',rid) < 1;
        continue when public._tb_bag_get(v_store,'wood','wood') * (cfg->>'fuel_wood')::int + public._tb_bag_get(v_store,'ore','coal') * (cfg->>'fuel_coal')::int < fuel;
        need := fuel;
        uw := least(public._tb_bag_get(v_store,'wood','wood'), ceil(need::numeric / (cfg->>'fuel_wood')::int))::int;
        need := need - least(need, uw * (cfg->>'fuel_wood')::int);
        v_store := public._tb_bag_add(v_store,'wood','wood', -uw);
        if need > 0 then uc := ceil(need::numeric / (cfg->>'fuel_coal')::int)::int; v_store := public._tb_bag_add(v_store,'ore','coal', -uc); end if;
        v_store := public._tb_bag_add(v_store,'ore', rid, -1);
        v_store := public._tb_bag_add(v_store,'goods', rid, 1);
        sm := sm + 1; smelts := smelts - 1; cnt := cnt + 1;
        exit when smelts <= 0;
      end loop;
      exit when cnt = 0;
    end loop;
  end if;
  update public.tambang_player set store = v_store, last_work = now_ts, updated_at = now_ts where user_id = uid;
  return public._tb_state(uid) || jsonb_build_object('worked', jsonb_build_object('wood', w, 'smelted', sm));
end $$;

-- KLAIM: Gudang -> Inventori. Tanpa batas harian; cadangan bahan bakar (10 kayu + 5 batu bara) tetap tinggal di Gudang.
create or replace function public.tambang_claim() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); s jsonb; b jsonb; k text; q bigint; moved bigint := 0; keep bigint;
begin
  p := public._tb_ensure(uid); s := p.store; b := p.bag;
  if public._tb_bag_total(s) < 1 then return jsonb_build_object('ok', false, 'reason', 'gudang-kosong'); end if;
  for k, q in select key, value::bigint from jsonb_each_text(s->'goods') loop
    if q > 0 then b := public._tb_bag_add(b,'goods',k,q); s := public._tb_bag_add(s,'goods',k,-q); moved := moved + q; end if;
  end loop;
  for k, q in select key, value::bigint from jsonb_each_text(s->'ore') loop
    keep := case when k = 'coal' then (cfg->>'keep_coal')::bigint else 0 end;
    if q - keep > 0 then b := public._tb_bag_add(b,'ore',k,q-keep); s := public._tb_bag_add(s,'ore',k,-(q-keep)); moved := moved + (q-keep); end if;
  end loop;
  q := coalesce((s->>'wood')::bigint,0) - (cfg->>'keep_wood')::bigint;
  if q > 0 then b := public._tb_bag_add(b,'wood','wood',q); s := public._tb_bag_add(s,'wood','wood',-q); moved := moved + q; end if;
  if moved < 1 then return jsonb_build_object('ok', false, 'reason', 'hanya-cadangan'); end if;
  update public.tambang_player set store = s, bag = b, claim_total = claim_total + moved, updated_at = now() where user_id = uid;
  return public._tb_state(uid) || jsonb_build_object('moved', moved);
end $$;

-- JUAL dari Inventori -> Koin. p_grp 'goods'|'ore'|'wood'; p_qty null = semua. Harga dari _tb_cfg().
create or replace function public.tambang_sell(p_grp text, p_item text, p_qty int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); price numeric; have bigint; q bigint; c bigint;
begin
  p := public._tb_ensure(uid);
  price := (cfg->'sell'->p_grp->>p_item)::numeric;
  if price is null then return jsonb_build_object('ok', false, 'reason', 'barang-tidak-ada'); end if;
  have := public._tb_bag_get(p.bag, p_grp, p_item);
  q := least(coalesce(p_qty, have), have);
  if q < 1 then return jsonb_build_object('ok', false, 'reason', 'inventori-kosong'); end if;
  c := (price * q)::bigint;
  update public.tambang_player set bag = public._tb_bag_add(bag, p_grp, p_item, -q), sell_n = sell_n + 1, updated_at = now() where user_id = uid returning sell_n into p.sell_n;
  perform public._wallet_apply(uid, c, 0, 'tb_sell', p.sell_n::text);
  return public._tb_state(uid) || jsonb_build_object('sold', q, 'coins', c);
end $$;

create or replace function public.tambang_sell_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); grp text; item text; price numeric; have bigint; total bigint := 0; n bigint := 0; b jsonb;
begin
  p := public._tb_ensure(uid); b := p.bag;
  for grp in select jsonb_object_keys(cfg->'sell') loop
    for item, price in select key, value::numeric from jsonb_each_text(cfg->'sell'->grp) loop
      have := public._tb_bag_get(b, grp, item);
      if have > 0 then total := total + (price * have)::bigint; n := n + have; b := public._tb_bag_add(b, grp, item, -have); end if;
    end loop;
  end loop;
  if n < 1 then return jsonb_build_object('ok', false, 'reason', 'inventori-kosong'); end if;
  update public.tambang_player set bag = b, sell_n = sell_n + 1, updated_at = now() where user_id = uid returning sell_n into p.sell_n;
  perform public._wallet_apply(uid, total, 0, 'tb_sell', p.sell_n::text);
  return public._tb_state(uid) || jsonb_build_object('sold', n, 'coins', total);
end $$;

-- ============ 5. Hak akses: hanya pengguna login ============
revoke all on function public.tambang_get(), public.tambang_unlock(int), public.tambang_upgrade(int,text), public.tambang_manager(int),
  public.tambang_boost(int), public.tambang_lift_upgrade(text), public.tambang_gudang_upgrade(text), public.tambang_hire(text),
  public.tambang_sweep(), public.tambang_work(), public.tambang_claim(), public.tambang_sell(text,text,int), public.tambang_sell_all()
  from public, anon;
grant execute on function public.tambang_get(), public.tambang_unlock(int), public.tambang_upgrade(int,text), public.tambang_manager(int),
  public.tambang_boost(int), public.tambang_lift_upgrade(text), public.tambang_gudang_upgrade(text), public.tambang_hire(text),
  public.tambang_sweep(), public.tambang_work(), public.tambang_claim(), public.tambang_sell(text,text,int), public.tambang_sell_all()
  to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611500001_tambang_world_fix_sell.sql
-- ---------------------------------------------------------------------------
-- Perbaikan: hasil jual memakai kunci 'earned' (bukan 'coins') agar tidak menimpa saldo dompet di JSON keadaan.
-- create or replace: aman dijalankan ulang, hak akses (grant) tetap.

create or replace function public.tambang_sell(p_grp text, p_item text, p_qty int default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); price numeric; have bigint; q bigint; c bigint;
begin
  p := public._tb_ensure(uid);
  price := (cfg->'sell'->p_grp->>p_item)::numeric;
  if price is null then return jsonb_build_object('ok', false, 'reason', 'barang-tidak-ada'); end if;
  have := public._tb_bag_get(p.bag, p_grp, p_item);
  q := least(coalesce(p_qty, have), have);
  if q < 1 then return jsonb_build_object('ok', false, 'reason', 'inventori-kosong'); end if;
  c := (price * q)::bigint;
  update public.tambang_player set bag = public._tb_bag_add(bag, p_grp, p_item, -q), sell_n = sell_n + 1, updated_at = now() where user_id = uid returning sell_n into p.sell_n;
  perform public._wallet_apply(uid, c, 0, 'tb_sell', p.sell_n::text);
  return public._tb_state(uid) || jsonb_build_object('sold', q, 'earned', c);
end $$;

create or replace function public.tambang_sell_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); p public.tambang_player; cfg jsonb := public._tb_cfg(); grp text; item text; price numeric; have bigint; total bigint := 0; n bigint := 0; b jsonb;
begin
  p := public._tb_ensure(uid); b := p.bag;
  for grp in select jsonb_object_keys(cfg->'sell') loop
    for item, price in select key, value::numeric from jsonb_each_text(cfg->'sell'->grp) loop
      have := public._tb_bag_get(b, grp, item);
      if have > 0 then total := total + (price * have)::bigint; n := n + have; b := public._tb_bag_add(b, grp, item, -have); end if;
    end loop;
  end loop;
  if n < 1 then return jsonb_build_object('ok', false, 'reason', 'inventori-kosong'); end if;
  update public.tambang_player set bag = b, sell_n = sell_n + 1, updated_at = now() where user_id = uid returning sell_n into p.sell_n;
  perform public._wallet_apply(uid, total, 0, 'tb_sell', p.sell_n::text);
  return public._tb_state(uid) || jsonb_build_object('sold', n, 'earned', total);
end $$;


-- ---------------------------------------------------------------------------
-- >>> 202611510001_cpu_coins_only_online_xp.sql
-- ---------------------------------------------------------------------------
-- Aturan ekonomi match (keputusan Rans, 26 Nov 2026):
--   * Online terverifikasi : XP, koin, poin, kemenangan, statistik (tidak berubah).
--   * Lawan CPU / room tak terverifikasi : TANPA XP, TANPA poin, tidak mengubah plays/wins/streak/statistik
--     (jadi tidak masuk leaderboard dan tidak menaikkan achievement/misi berbasis statistik).
--     Hanya koin, maksimal 5 hasil per hari WIB (reason ledger 'match_cpu').
--   * Hasil CPU ke-6 dst di hari yang sama: diabaikan penuh -> {ok:true, ignored:'cpu_daily_limit'}.
-- Alasan: XP tanpa batas membuka hadiah level-up yang melewati batas koin harian, dan statistik CPU
-- (dikirim klien) membayar emerald lewat achievement. Lihat docs/planing/audit-ekonomi.md.

create or replace function public.submit_match_result(
  p_match_id text,
  p_won boolean,
  p_name text,
  p_xp_total bigint default 0,
  p_room_id uuid default null,
  p_mode text default null,
  p_players int default null,
  p_stats jsonb default null
) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
#variable_conflict use_column
declare
  c_xp_win  constant int := 120;
  c_xp_loss constant int := 40;
  c_pts_win constant int := 100;
  c_pts_loss constant int := 10;
  c_coin_win       constant bigint := 40;
  c_coin_loss      constant bigint := 15;
  c_coin_win_cpu   constant bigint := 10;
  c_coin_loss_cpu  constant bigint := 5;
  c_coin_daily_cap constant bigint := 300;  -- batas koin match ONLINE per hari WIB
  c_cpu_daily_max  constant int := 5;       -- jumlah hasil CPU yang boleh dibayar per hari WIB
  c_ingame_coin_online constant int := 60;
  c_ingame_xp_online   constant int := 60;
  c_ingame_coin_cpu    constant int := 30;
  v_uid    uuid := auth.uid();
  v_name   text := left(btrim(coalesce(p_name, '')), 24);
  v_wk     date := (date_trunc('week', now() at time zone 'utc'))::date;
  v_rows   integer;
  v_s      public.player_stats;
  v_room   public.game_rooms;
  v_online boolean := false;
  v_won    boolean := coalesce(p_won, false);
  v_key    text := p_match_id;
  v_widx   int;
  v_winner text;
  v_pts    int;
  v_gain   int;
  v_xp     bigint;
  v_coins  bigint := 0;
  v_ig_coin bigint := 0;
  v_ig_xp  int := 0;
  v_today  bigint;
  v_cpu_n  int;
  v_dice  int := public._clamp_json_int(p_stats, 'dice', 300);
  v_lad   int := public._clamp_json_int(p_stats, 'ladders', 60);
  v_snk   int := public._clamp_json_int(p_stats, 'snakes', 60);
  v_skl   int := public._clamp_json_int(p_stats, 'skills', 100);
  v_drg   int := public._clamp_json_int(p_stats, 'dragon_hits', 100);
  v_ids   text[] := '{}';
  v_swins text[];
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_match_id is null or char_length(p_match_id) not between 1 and 80 then raise exception 'BAD_MATCH_ID'; end if;
  if v_name = '' then v_name := 'Player'; end if;

  if p_room_id is not null then
    if not public.is_game_room_member(p_room_id) then raise exception 'ROOM_ACCESS_DENIED'; end if;
    select * into v_room from public.game_rooms where id = p_room_id;
    if v_room.status <> 'finished' then
      return jsonb_build_object('ok', false, 'reason', 'room_not_finished');
    end if;
    v_widx := case when (v_room.game_state -> 'snapshot' ->> 'winnerIndex') ~ '^[0-9]+$'
                   then (v_room.game_state -> 'snapshot' ->> 'winnerIndex')::int end;
    v_winner := case when v_widx is not null then v_room.game_state -> 'snapshot' -> 'players' -> v_widx ->> 'networkId' end;
    if v_winner is null then
      return jsonb_build_object('ok', false, 'reason', 'no_result');
    end if;
    if public._room_is_verified(p_room_id) then
      v_online := true;
      v_won := (v_winner = v_uid::text);   -- klaim klien (p_won) diabaikan
    end if;
  end if;

  ------------------------------------------------------------------
  -- JALUR CPU / room tak terverifikasi: hanya koin, maks 5 per hari.
  ------------------------------------------------------------------
  if not v_online then
    perform public._wallet_ensure(v_uid);
    perform 1 from public.player_wallet where user_id = v_uid for update;   -- serialisasi: batas 5x tidak bisa dilompati paralel

    select count(*) into v_cpu_n from public.wallet_ledger
      where user_id = v_uid and reason = 'match_cpu' and created_at >= public._wib_day_start();
    if v_cpu_n >= c_cpu_daily_max then
      return jsonb_build_object('ok', true, 'ignored', 'cpu_daily_limit', 'online', false, 'cpu_left', 0);
    end if;

    insert into public.player_match_results(user_id, match_id) values (v_uid, v_key) on conflict do nothing;
    get diagnostics v_rows = row_count;
    if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

    v_coins   := case when v_won then c_coin_win_cpu else c_coin_loss_cpu end;
    v_ig_coin := public._clamp_json_int(p_stats, 'ingame_coins', c_ingame_coin_cpu);
    perform public._wallet_apply(v_uid, v_coins + v_ig_coin, 0, 'match_cpu', v_key);

    insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
    values (v_uid, v_key, v_won, 'cpu',
            case when p_players between 1 and 8 then p_players end, 0, 0,
            jsonb_build_object('ingame_coins', v_ig_coin))
    on conflict do nothing;
    delete from public.player_match_history h
    where h.user_id = v_uid
      and h.id not in (select id from public.player_match_history
                       where user_id = v_uid order by created_at desc, id desc limit 50);

    return jsonb_build_object('ok', true, 'duplicate', false, 'won', v_won, 'online', false,
                              'points', 0, 'xp_gain', 0, 'reward_coins', v_coins,
                              'ingame_coins', v_ig_coin, 'ingame_xp', 0,
                              'cpu_left', c_cpu_daily_max - v_cpu_n - 1);
  end if;

  ------------------------------------------------------------------
  -- JALUR ONLINE terverifikasi (logika sama seperti 202611340001).
  ------------------------------------------------------------------
  v_ig_coin := public._clamp_json_int(p_stats, 'ingame_coins', c_ingame_coin_online);
  v_ig_xp   := public._clamp_json_int(p_stats, 'ingame_xp',    c_ingame_xp_online);

  v_gain := (case when v_won then c_xp_win else c_xp_loss end) + v_ig_xp;
  v_pts  := case when v_won then c_pts_win else c_pts_loss end;

  insert into public.player_stats(user_id, name) values (v_uid, v_name) on conflict (user_id) do nothing;
  select * into v_s from public.player_stats where user_id = v_uid for update;

  if v_s.last_match_at is not null and v_s.last_match_at > now() - interval '45 seconds' then
    return jsonb_build_object('ok', true, 'ignored', 'too_fast');
  end if;

  perform 1 from public.player_room_credits
    where user_id = v_uid and room_id = p_room_id and credited_at > now() - interval '3 minutes';
  if found then return jsonb_build_object('ok', true, 'duplicate', true); end if;
  insert into public.player_room_credits(user_id, room_id, credited_at) values (v_uid, p_room_id, now())
    on conflict (user_id, room_id) do update set credited_at = excluded.credited_at;
  v_key := left('room:' || p_room_id::text || ':' || to_char(now() at time zone 'utc', 'YYYYMMDDHH24MISS'), 80);

  insert into public.player_match_results(user_id, match_id) values (v_uid, v_key) on conflict do nothing;
  get diagnostics v_rows = row_count;
  if v_rows = 0 then return jsonb_build_object('ok', true, 'duplicate', true); end if;

  if v_s.week_key <> v_wk then v_s.week_key := v_wk; v_s.week_points := 0; end if;
  v_xp := least(v_s.xp + v_gain, 1000000);

  v_swins := v_s.skill_wins;
  if v_won and p_stats is not null and jsonb_typeof(p_stats -> 'skill_ids') = 'array' then
    select coalesce(array_agg(left(x, 30)), '{}') into v_ids
    from (select jsonb_array_elements_text(p_stats -> 'skill_ids') as x limit 8) q
    where btrim(x) <> '';
    select coalesce(array_agg(x order by x), '{}') into v_swins
    from (select distinct x from unnest(v_s.skill_wins || v_ids) as x limit 40) q;
  end if;

  update public.player_stats set
    name          = v_name,
    xp            = v_xp,
    level         = public.level_from_xp(v_xp),
    plays         = v_s.plays + 1,
    wins          = v_s.wins + (case when v_won then 1 else 0 end),
    streak        = case when v_won then v_s.streak + 1 else 0 end,
    best_streak   = greatest(v_s.best_streak, case when v_won then v_s.streak + 1 else 0 end),
    points        = v_s.points + v_pts,
    week_key      = v_s.week_key,
    week_points   = v_s.week_points + v_pts,
    dice_rolls    = v_s.dice_rolls + v_dice,
    ladders       = v_s.ladders + v_lad,
    snakes        = v_s.snakes + v_snk,
    skills_used   = v_s.skills_used + v_skl,
    dragon_hits   = v_s.dragon_hits + v_drg,
    skill_wins    = v_swins,
    last_match_at = now(),
    updated_at    = now()
  where user_id = v_uid;

  insert into public.player_match_history(user_id, match_id, won, mode, players, xp_gain, points, detail)
  values (v_uid, v_key, v_won, 'online',
          case when p_players between 1 and 8 then p_players end,
          (v_xp - v_s.xp)::int, v_pts,
          jsonb_build_object('dice', v_dice, 'ladders', v_lad, 'snakes', v_snk, 'skills', v_skl, 'dragon_hits', v_drg,
                             'ingame_coins', v_ig_coin, 'ingame_xp', v_ig_xp))
  on conflict do nothing;

  delete from public.player_match_history h
  where h.user_id = v_uid
    and h.id not in (select id from public.player_match_history
                     where user_id = v_uid order by created_at desc, id desc limit 50);

  v_coins := case when v_won then c_coin_win else c_coin_loss end;
  perform public._wallet_ensure(v_uid);
  perform 1 from public.player_wallet where user_id = v_uid for update;
  select coalesce(sum(delta_coins), 0) into v_today from public.wallet_ledger
    where user_id = v_uid and reason = 'match' and created_at >= public._wib_day_start();
  v_coins := greatest(least(v_coins, c_coin_daily_cap - v_today), 0);
  v_ig_coin := greatest(least(v_ig_coin, c_coin_daily_cap - v_today - v_coins), 0);
  if v_coins + v_ig_coin > 0 then perform public._wallet_apply(v_uid, v_coins + v_ig_coin, 0, 'match', v_key); end if;

  return jsonb_build_object('ok', true, 'duplicate', false, 'won', v_won, 'online', true,
                            'points', v_pts, 'xp_gain', (v_xp - v_s.xp)::int, 'reward_coins', v_coins,
                            'ingame_coins', v_ig_coin, 'ingame_xp', least(v_ig_xp, (v_xp - v_s.xp)::int));
end;
$$;
revoke all on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) from public, anon;
grant execute on function public.submit_match_result(text, boolean, text, bigint, uuid, text, int, jsonb) to authenticated;


-- ---------------------------------------------------------------------------
-- >>> 202611520001_cpu_boss_off_chest_no_xp.sql
-- ---------------------------------------------------------------------------
-- Lanjutan aturan ekonomi 26 Nov 2026 (lihat docs/planing/sisa-audit.md):
--   1. Hadiah boss lawan CPU dimatikan. Klaimnya tidak bisa diverifikasi server (token bebas) dan
--      melewati aturan "CPU hanya koin, maks 5 hasil/hari" (3 x 100 koin/hari tanpa main).
--      Hadiah boss online (claim_boss_reward) tidak berubah.
--   2. Peti tidak lagi memberi XP (XP hanya dari match online). Kunci 'xp' tetap ada di hasil (bernilai 0)
--      supaya klien lama tidak rusak; klien menyembunyikan hadiah bernilai nol.

create or replace function public.claim_cpu_boss_reward(p_token text)
returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  return jsonb_build_object('ok', false, 'reason', 'nonaktif');
end;
$$;
revoke all on function public.claim_cpu_boss_reward(text) from public, anon;
grant execute on function public.claim_cpu_boss_reward(text) to authenticated;

create or replace function public._chest_roll(p_kind text)
returns jsonb language plpgsql as $$
declare v_c int; v_g int := 0; v_x int := 0; v_pc numeric; v_pw text; v_pmax int;
begin
  if p_kind = 'wood' then
    v_c := 50 + floor(random() * 51)::int;  v_pc := 0.05; v_pmax := 100;
  elsif p_kind = 'silver' then
    v_c := 150 + floor(random() * 101)::int; v_pc := 0.12; v_pmax := 200;
    if random() < 0.10 then v_g := 1; end if;
  elsif p_kind = 'gold' then
    v_c := 350 + floor(random() * 151)::int; v_g := 1; v_pc := 0.20;
  elsif p_kind = 'diamond' then
    v_c := 1000 + floor(random() * 401)::int; v_g := 3; v_pc := 0.35;
  else
    raise exception 'BAD_CHEST_KIND';
  end if;
  if random() < v_pc then   -- undian berbobot 1/harga (perlombaan eksponensial: kunci = -ln(u) * harga, terkecil menang)
    select id into v_pw from public.item_catalog
     where kind = 'powerup' and price_coins is not null and (v_pmax is null or price_coins <= v_pmax)
     order by (-ln(1 - random())) * price_coins limit 1;
  end if;
  return jsonb_build_object('coins', v_c, 'gems', v_g, 'xp', v_x, 'power', v_pw);
end;
$$;


-- ---------------------------------------------------------------------------
-- >>> 202611530001_item_mats.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202611540001_tambang_wood_economy.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202612010001_tambang_wood_state_fix.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202612020001_skin_duel_characters.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202612030001_pvp_duel_gear.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202612030002_leave_report.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202612050001_hearts_shop_chest.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202612060001_hearts_daily_ask.sql
-- ---------------------------------------------------------------------------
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


-- ---------------------------------------------------------------------------
-- >>> 202612060001_tambang_power_to_inventory.sql
-- ---------------------------------------------------------------------------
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

