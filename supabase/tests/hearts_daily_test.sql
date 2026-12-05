-- Tes migrasi 202612060001_hearts_daily_ask.sql (paha gratis harian, bonus misi, minta paha). DB UJI dengan SEMUA migrasi:
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/hearts_daily_test.sql
\set ON_ERROR_STOP 1
begin;
insert into auth.users(id) select ('cccccccc-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid from generate_series(1, 3) i;
insert into public.friendships(user_id, friend_id, friend_name) values
  ('cccccccc-0000-0000-0000-000000000001', 'cccccccc-0000-0000-0000-000000000002', 'B'),
  ('cccccccc-0000-0000-0000-000000000002', 'cccccccc-0000-0000-0000-000000000001', 'A');
create temp table out(k text, v jsonb);
grant all on out to authenticated;

-- paha gratis harian
set role authenticated; select set_config('request.jwt.claim.sub','cccccccc-0000-0000-0000-000000000001',false);
insert into out select 'g0', public.hearts_get();
insert into out select 'd1', public.hearts_daily_claim();
insert into out select 'd2', public.hearts_daily_claim();
insert into out select 'g1', public.hearts_get();
reset role;
do $$ begin
  assert (select v->>'daily_ready' from out where k='g0') = 'true';
  assert (select v->>'ok' from out where k='d1') = 'true' and (select (v->>'hearts')::int from out where k='d1') = 6, '5 + 1 gratis (boleh > 5)';
  assert (select v->>'reason' from out where k='d2') = 'sudah-klaim', '1x / hari';
  assert (select v->>'daily_ready' from out where k='g1') = 'false';
end $$;
update public.player_hearts set daily_day = public._hg_today() - 1 where user_id = 'cccccccc-0000-0000-0000-000000000001';
do $$ begin assert (select daily_day < public._hg_today() from public.player_hearts where user_id = 'cccccccc-0000-0000-0000-000000000001'), 'kemarin -> siap lagi'; end $$;

-- minta paha
set role authenticated; select set_config('request.jwt.claim.sub','cccccccc-0000-0000-0000-000000000002',false);
insert into out select 'r1', public.hearts_request('cccccccc-0000-0000-0000-000000000001');
insert into out select 'r2', public.hearts_request('cccccccc-0000-0000-0000-000000000001');
insert into out select 'r3', public.hearts_request('cccccccc-0000-0000-0000-000000000003');
insert into out select 'r4', public.hearts_request('cccccccc-0000-0000-0000-000000000002');
insert into out select 'fb', public.hearts_friends();
select set_config('request.jwt.claim.sub','cccccccc-0000-0000-0000-000000000001',false);
insert into out select 'fa', public.hearts_friends();
reset role;
do $$ begin
  assert (select v->>'ok' from out where k='r1') = 'true';
  assert (select v->>'reason' from out where k='r2') = 'sudah-minta';
  assert (select v->>'reason' from out where k='r3') = 'bukan-teman';
  assert (select v->>'reason' from out where k='r4') = 'diri-sendiri';
  assert (select (e->>'asked_today')::boolean from jsonb_array_elements((select v->'friends' from out where k='fb')) e) = true, 'B melihat: sudah minta ke A';
  assert (select (e->>'requested_me')::boolean from jsonb_array_elements((select v->'friends' from out where k='fa')) e) = true, 'A melihat: B minta aku';
  assert (select (e->>'asked_today')::boolean from jsonb_array_elements((select v->'friends' from out where k='fa')) e) = false;
end $$;

-- bonus misi harian memberi 1 paha
select public._wallet_ensure('cccccccc-0000-0000-0000-000000000001');
select public._quest_roll('cccccccc-0000-0000-0000-000000000001');
update public.player_quest set claimed = array(select d.id from public._quest_defs() d) where user_id = 'cccccccc-0000-0000-0000-000000000001';
update public.player_hearts set hearts = 2, regen_at = now() where user_id = 'cccccccc-0000-0000-0000-000000000001';
set role authenticated; select set_config('request.jwt.claim.sub','cccccccc-0000-0000-0000-000000000001',false);
insert into out select 'qb', public.quest_claim_bonus();
reset role;
do $$ begin
  assert (select v->>'ok' from out where k='qb') = 'true', (select v::text from out where k='qb');
  assert (select (v->>'hearts')::int from out where k='qb') = 1;
  assert (select hearts from public.player_hearts where user_id = 'cccccccc-0000-0000-0000-000000000001') = 3, '2 + 1 bonus';
end $$;

rollback;
\echo 'hearts_daily_test: semua lulus'
