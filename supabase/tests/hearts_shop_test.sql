-- Tes migrasi 202612050001_hearts_shop_chest.sql (beli paha + paha dari chest). DB UJI dengan SEMUA migrasi terpasang:
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/hearts_shop_test.sql
\set ON_ERROR_STOP 1
begin;
insert into auth.users(id) values ('dddddddd-0000-0000-0000-000000000001'), ('dddddddd-0000-0000-0000-000000000002');
create temp table out(k text, v jsonb);
grant all on out to authenticated;

select public._wallet_ensure('dddddddd-0000-0000-0000-000000000001');
update public.player_wallet set gems = 100 where user_id = 'dddddddd-0000-0000-0000-000000000001';

set role authenticated; select set_config('request.jwt.claim.sub','dddddddd-0000-0000-0000-000000000001',false);
insert into out select 'get', public.hearts_get();
insert into out select 'full', public.hearts_buy();
insert into out select 'c1', public.hearts_consume();
insert into out select 'c2', public.hearts_consume();
insert into out select 'c3', public.hearts_consume();
insert into out select 'b1', public.hearts_buy();
insert into out select 'b2', public.hearts_buy();
insert into out select 'b3', public.hearts_buy();
insert into out select 'b4', public.hearts_buy();
reset role;
do $$ begin
  assert (select (v->>'buy_price')::int from out where k='get') = 1 and (select (v->>'buy_left')::int from out where k='get') = 10;
  assert (select v->>'reason' from out where k='full') = 'sudah-penuh', 'stok penuh tidak bisa beli';
  assert (select (v->>'hearts')::int from out where k='b1') = 3, '2 + 1 = 3';
  assert (select (v->>'buy_left')::int from out where k='b1') = 9;
  assert (select (v->>'paid')::int from out where k='b1') = 1 and (select (v->>'buy_price')::int from out where k='b1') = 3, 'beli 1 = 1, berikutnya 3';
  assert (select (v->>'paid')::int from out where k='b2') = 3 and (select (v->>'paid')::int from out where k='b3') = 5, 'beli 2 = 3, beli 3 = 5';
  assert array(select public._hb_price(i) from generate_series(0, 8) i) = array[1,3,5,7,10,15,20,25,30], 'tangga harga';
  assert (select (v->>'hearts')::int from out where k='b3') = 5;
  assert (select v->>'reason' from out where k='b4') = 'sudah-penuh';
  assert (select gems from public.player_wallet where user_id='dddddddd-0000-0000-0000-000000000001') = 91, '1 + 3 + 5 Emerald terpotong';
end $$;

-- batas harian & saldo kurang
update public.player_hearts set hearts = 0, regen_at = now(), buy_day = public._hg_today(), buy_n = 10 where user_id='dddddddd-0000-0000-0000-000000000001';
set role authenticated; select set_config('request.jwt.claim.sub','dddddddd-0000-0000-0000-000000000001',false);
insert into out select 'cap', public.hearts_buy();
reset role;
update public.player_hearts set buy_n = 0 where user_id='dddddddd-0000-0000-0000-000000000001';
update public.player_wallet set gems = 0 where user_id='dddddddd-0000-0000-0000-000000000001';
set role authenticated; select set_config('request.jwt.claim.sub','dddddddd-0000-0000-0000-000000000001',false);
insert into out select 'poor', public.hearts_buy();
reset role;
do $$ begin
  assert (select v->>'reason' from out where k='cap') = 'batas-harian';
  assert (select v->>'reason' from out where k='poor') = 'gem-kurang';
  assert (select gems from public.player_wallet where user_id='dddddddd-0000-0000-0000-000000000001') = 0, 'gagal beli tidak memotong';
end $$;

-- _hg_grant: stok penuh -> boleh > 5; sedang isi ulang -> tidak hilang
update public.player_hearts set hearts = 5, regen_at = now() where user_id='dddddddd-0000-0000-0000-000000000001';
select public._hg_grant('dddddddd-0000-0000-0000-000000000001', 2);
do $$ begin assert (select hearts from public.player_hearts where user_id='dddddddd-0000-0000-0000-000000000001') = 7; end $$;
update public.player_hearts set hearts = 3, regen_at = now() - interval '30 minutes' where user_id='dddddddd-0000-0000-0000-000000000001';
select public._hg_grant('dddddddd-0000-0000-0000-000000000001', 1);
do $$ begin assert (select hearts from public.player_hearts where user_id='dddddddd-0000-0000-0000-000000000001') = 6, '3 + 2 isi ulang + 1 = 6'; end $$;

-- _chest_roll: Diamond selalu 2 paha; lainnya 0..1; Kayu paling jarang
do $$ declare i int; v jsonb; w int := 0; s int := 0; h int; begin
  for i in 1..400 loop
    v := public._chest_roll('diamond'); assert (v->>'hearts')::int = 2, 'diamond = 2 paha';
    h := (public._chest_roll('wood')->>'hearts')::int; assert h between 0 and 1; w := w + h;
    h := (public._chest_roll('silver')->>'hearts')::int; assert h between 0 and 1; s := s + h;
  end loop;
  assert s > w, 'perak lebih sering dari kayu (' || s || ' vs ' || w || ')';
end $$;

-- chest_collect memberi paha
update public.player_hearts set hearts = 1, regen_at = now() where user_id='dddddddd-0000-0000-0000-000000000001';
insert into public.player_chest(user_id, kind, source, status) values ('dddddddd-0000-0000-0000-000000000001', 'diamond', 'daily', 'stored');
create temp table cid as select id from public.player_chest where user_id='dddddddd-0000-0000-0000-000000000001' order by id desc limit 1;
grant all on cid to authenticated;
set role authenticated; select set_config('request.jwt.claim.sub','dddddddd-0000-0000-0000-000000000001',false);
insert into out select 'col', public.chest_collect((select id from cid));
reset role;
do $$ begin
  assert (select v->>'ok' from out where k='col') = 'true', (select v::text from out where k='col');
  assert (select (v->>'hearts')::int from out where k='col') = 2;
  assert (select hearts from public.player_hearts where user_id='dddddddd-0000-0000-0000-000000000001') = 3, '1 + 2 dari chest';
end $$;

-- chest_buy (beli di toko) juga memberi paha
update public.player_wallet set coins = 100000000, gems = 1000 where user_id='dddddddd-0000-0000-0000-000000000001';
update public.player_hearts set hearts = 0, regen_at = now() where user_id='dddddddd-0000-0000-0000-000000000001';
set role authenticated; select set_config('request.jwt.claim.sub','dddddddd-0000-0000-0000-000000000001',false);
insert into out select 'shop', public.chest_buy('diamond');
reset role;
do $$ begin
  assert (select v->>'ok' from out where k='shop') = 'true', (select v::text from out where k='shop');
  assert (select (v->>'hearts')::int from out where k='shop') = 2;
  assert (select hearts from public.player_hearts where user_id='dddddddd-0000-0000-0000-000000000001') = 2;
end $$;

rollback;
\echo 'hearts_shop_test: semua lulus'
