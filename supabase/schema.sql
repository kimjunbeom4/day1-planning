-- ==========================================================
-- 오름 별자리 — Supabase 표 · 접근 규칙(RLS) · 처음 데이터
-- ----------------------------------------------------------
-- Supabase 대시보드 > SQL Editor에서 한 번 실행해요. 다시 실행해도 되게 만들었어요
-- (오름·별자리 데이터는 처음 넣을 때만 들어가고, 이미 있으면 그대로 둬요).
-- 키는 이 파일에 없어요. 앱은 공개용 키(publishable/anon)만 쓰고,
-- service_role 키는 어디에도 쓰지 않아요. 모든 막기는 아래 RLS가 해요.
--
-- 표
--   profiles       가입자 (아이디·역할). 비밀번호는 Supabase Auth가 bcrypt 해시로 따로 보관해요
--   records        고르기 기록 (회원 한 명당 200개까지)
--   stars          켠 별 (회원 한 명이 오름 하나에 하나)
--   oreums         서비스 데이터: 오름
--   constellations 서비스 데이터: 별자리
-- 관리자 만들기 (가입 화면으로는 못 만들어요. 대시보드 SQL Editor에서만):
--   update public.profiles set role = 'admin' where username = '아이디';
-- ==========================================================

-- ---------- 1. 가입자 ----------
create table if not exists public.profiles (
  id         uuid primary key references auth.users(id) on delete cascade,
  username   text not null unique check (username ~ '^[a-z0-9_]{4,20}$'),
  role       text not null default 'user' check (role in ('user', 'admin')),
  created_at timestamptz not null default now()
);
alter table public.profiles enable row level security;

-- 관리자인지: 요청마다 profiles.role을 다시 읽어요
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.profiles where id = (select auth.uid()) and role = 'admin');
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

-- 가입하면 profiles 줄을 만들어요. 앱의 가입(아이디@oreum.local)만 받고, 역할은 늘 'user'예요
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare u text;
begin
  if new.email is null or new.email !~ '^[a-z0-9_]{4,20}@oreum\.local$' then
    raise exception '앱의 아이디 가입만 받아요' using errcode = '22023';
  end if;
  u := split_part(new.email, '@', 1);
  insert into public.profiles (id, username, role) values (new.id, u, 'user');
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 자기 계정 지우기 (자기 것만, 기록도 같이 지워져요)
create or replace function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception '로그인이 필요해요' using errcode = '42501'; end if;
  delete from auth.users where id = (select auth.uid());
end $$;
revoke all on function public.delete_my_account() from public;
grant execute on function public.delete_my_account() to authenticated;

-- ---------- 2. 고르기 기록 ----------
create table if not exists public.records (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  input      jsonb not null check (jsonb_typeof(input) = 'object'),
  weather    text check (weather in ('sun', 'after', 'rain')),
  relaxed    int check (relaxed in (30, 60, 120)),
  results    jsonb not null check (jsonb_typeof(results) = 'array' and jsonb_array_length(results) between 1 and 3),
  check (octet_length(input::text) + octet_length(results::text) < 8000)
);
create index if not exists records_user_time on public.records (user_id, created_at desc);
alter table public.records enable row level security;

-- 누구 기록인지·언제인지는 서버가 정해요 (보낸 값은 무시), 한 사람당 200개까지
create or replace function public.records_before_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.user_id := (select auth.uid());
  new.created_at := now();
  if new.user_id is null then raise exception '로그인이 필요해요' using errcode = '42501'; end if;
  if (select count(*) from public.records where user_id = new.user_id) >= 200 then
    raise exception '기록은 200개까지 저장할 수 있어요' using errcode = '23514';
  end if;
  return new;
end $$;
drop trigger if exists records_before_insert on public.records;
create trigger records_before_insert before insert on public.records
  for each row execute function public.records_before_insert();

-- ---------- 2-1. 켠 별 ----------
-- 한 사람이 오름 하나에 별 하나. 누구 별인지는 서버가 정하고, 켠 때는 30일 전~지금만 받아요.
-- oreum_id에 외래 키를 걸지 않은 까닭: 관리자가 오름을 지워도 가족이 켠 별은 남아야 해요
create table if not exists public.stars (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  oreum_id   text not null check (oreum_id ~ '^[a-z0-9_]{2,30}$'),
  lit_at     timestamptz not null default now(),
  weather    text check (weather in ('sun', 'after', 'rain')),
  method     text not null default 'gps' check (method in ('gps', 'qr')),
  postponed  text check (postponed in ('afternoon', 'tomorrow')),
  primary key (user_id, oreum_id)
);
alter table public.stars enable row level security;

create or replace function public.stars_before_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.user_id := (select auth.uid());
  -- 인터넷이 약해 늦게 보낸 별도 켠 날이 맞게: 보낸 때를 쓰되 30일 전~지금 사이로 맞춰요
  new.lit_at := least(greatest(coalesce(new.lit_at, now()), now() - interval '30 days'), now());
  if new.user_id is null then raise exception '로그인이 필요해요' using errcode = '42501'; end if;
  if not exists (select 1 from public.oreums where id = new.oreum_id) then
    raise exception '없는 오름이에요' using errcode = '23514';
  end if;
  return new;
end $$;
drop trigger if exists stars_before_insert on public.stars;
create trigger stars_before_insert before insert on public.stars
  for each row execute function public.stars_before_insert();

-- 자기 별만 보고, 켜고, 지워요 (관리자도 남의 별은 못 봐요). update 규칙은 없어요 → 켠 날을 못 바꿔요
revoke all on public.stars from anon, authenticated;
grant select, insert, delete on public.stars to authenticated;
drop policy if exists stars_read on public.stars;
create policy stars_read on public.stars for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists stars_add on public.stars;
create policy stars_add on public.stars for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists stars_remove on public.stars;
create policy stars_remove on public.stars for delete to authenticated using (user_id = (select auth.uid()));

-- ---------- 3. 서비스 데이터: 별자리 · 오름 ----------
create table if not exists public.constellations (
  id     text primary key check (id ~ '^[a-z0-9_-]{2,30}$'),
  sort   int not null default 0,
  name   text not null check (char_length(name) between 1 and 30),
  note   text check (char_length(note) <= 200),
  status text not null default '확인 필요' check (status in ('확인 필요', '확인함'))
);
alter table public.constellations enable row level security;

-- 고르기 조건(match) 모양 검사
create or replace function public.valid_match(m jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select jsonb_typeof(m) = 'object'
     and jsonb_typeof(m->'ages') = 'array' and jsonb_array_length(m->'ages') > 0
     and (m->'ages') <@ '["4-6","7-9","10+","adult"]'::jsonb
     and jsonb_typeof(m->'walk') = 'array' and jsonb_array_length(m->'walk') > 0
     and (m->'walk') <@ '[30,60,120]'::jsonb
     and jsonb_typeof(m->'transport') = 'array' and jsonb_array_length(m->'transport') > 0
     and (m->'transport') <@ '["car","bus","taxi"]'::jsonb
     and jsonb_typeof(m->'when') = 'array' and jsonb_array_length(m->'when') > 0
     and (m->'when') <@ '["morning","afternoon"]'::jsonb
     and (m->>'rain') in ('ok', 'careful', 'avoid');
$$;

create table if not exists public.oreums (
  id            text primary key constraint oreum_id check (id ~ '^[a-z0-9_]{2,30}$'),
  sort          int not null default 0,
  img           text constraint oreum_img check (img ~ '^images/[A-Za-z0-9._-]{1,60}\.png$'),
  name          text not null constraint oreum_name check (char_length(name) between 1 and 30 and name !~ '[<>]'),
  area          text not null constraint oreum_area check (area in ('동쪽', '서쪽', '제주시', '서귀포')),
  lat           numeric(4,2) not null constraint oreum_lat check (lat between 33.0 and 33.7),
  lng           numeric(5,2) not null constraint oreum_lng check (lng between 126.1 and 127.0),
  h             int not null constraint oreum_h check (h between 0 and 2000),
  t             int not null constraint oreum_t check (t between 5 and 300),
  lvl           text not null constraint oreum_lvl check (lvl in ('쉬운 길', '보통 길', '어려운 길')),
  fam           boolean not null default false,
  park          text constraint oreum_park check (char_length(park) <= 60 and park !~ '[<>]'),
  wc            text constraint oreum_wc check (char_length(wc) <= 60 and wc !~ '[<>]'),
  bus           int constraint oreum_bus check (bus between 0 and 120),
  stairs        text constraint oreum_stairs check (char_length(stairs) <= 60 and stairs !~ '[<>]'),
  reserve       boolean not null default false,
  crowd         text constraint oreum_crowd check (char_length(crowd) <= 60 and crowd !~ '[<>]'),
  notice        text constraint oreum_notice check (char_length(notice) <= 60 and notice !~ '[<>]'),
  constellation text references public.constellations(id) on delete set null,
  description   text not null constraint oreum_desc check (char_length(description) between 1 and 120 and description !~ '[<>]'),
  tags          text[] not null default '{}' constraint oreum_tags check (cardinality(tags) <= 10),
  match         jsonb not null constraint oreum_match check (public.valid_match(match)),
  status        text not null default '확인 필요' constraint oreum_status check (status in ('확인 필요', '확인함')),
  updated_at    timestamptz not null default now()
);
alter table public.oreums enable row level security;

create or replace function public.oreums_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if (select count(*) from public.oreums) <= 3 then
      raise exception '오름은 3곳 이상 남겨 두어야 해요' using errcode = '23514';
    end if;
    return old;
  end if;
  if tg_op = 'UPDATE' then new.id := old.id; end if;   -- 아이디는 못 바꿔요
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists oreums_guard on public.oreums;
create trigger oreums_guard before insert or update or delete on public.oreums
  for each row execute function public.oreums_guard();

-- ---------- 4. 접근 권한 (표 단위) ----------
-- 이 프로젝트는 '새 표에 자동 API 권한'을 끈 채 만들어서, 필요한 것만 하나씩 열어요
revoke all on public.profiles, public.records, public.oreums, public.constellations from anon, authenticated;
grant select on public.profiles to authenticated;
grant select, insert, delete on public.records to authenticated;
grant select on public.oreums, public.constellations to anon, authenticated;
grant insert, update, delete on public.oreums, public.constellations to authenticated;

-- ---------- 5. 접근 규칙 (줄 단위, RLS) ----------
drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles for select to authenticated
  using (id = (select auth.uid()) or (select public.is_admin()));
-- profiles에는 insert·update·delete 규칙이 없어요 → 역할(role)을 누구도 앱으로 못 바꿔요

drop policy if exists records_read on public.records;
create policy records_read on public.records for select to authenticated
  using (user_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists records_add on public.records;
create policy records_add on public.records for insert to authenticated
  with check (user_id = (select auth.uid()));
drop policy if exists records_remove on public.records;
create policy records_remove on public.records for delete to authenticated
  using (user_id = (select auth.uid()));
-- records에는 update 규칙이 없어요 → 기록은 고칠 수 없어요 (관리자도)

drop policy if exists oreums_read on public.oreums;
create policy oreums_read on public.oreums for select to anon, authenticated using (true);
drop policy if exists oreums_admin_add on public.oreums;
create policy oreums_admin_add on public.oreums for insert to authenticated with check ((select public.is_admin()));
drop policy if exists oreums_admin_edit on public.oreums;
create policy oreums_admin_edit on public.oreums for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
drop policy if exists oreums_admin_remove on public.oreums;
create policy oreums_admin_remove on public.oreums for delete to authenticated using ((select public.is_admin()));

drop policy if exists cons_read on public.constellations;
create policy cons_read on public.constellations for select to anon, authenticated using (true);
drop policy if exists cons_admin_add on public.constellations;
create policy cons_admin_add on public.constellations for insert to authenticated with check ((select public.is_admin()));
drop policy if exists cons_admin_edit on public.constellations;
create policy cons_admin_edit on public.constellations for update to authenticated using ((select public.is_admin())) with check ((select public.is_admin()));
drop policy if exists cons_admin_remove on public.constellations;
create policy cons_admin_remove on public.constellations for delete to authenticated using ((select public.is_admin()));

-- ---------- 6. 처음 데이터 (docs/app/data/oreums.json 2026-12-17 초안에서 만듦) ----------
insert into public.constellations (id, sort, name, note, status) values
  ('east-field', 0, '동쪽 들판 별자리', null, '확인 필요'),
  ('sea-bridge', 1, '바다로 가는 다리', '다음 별자리 초안. 할망이 육지 쪽으로 다리를 놓으려던 이야기라서, 북쪽 바닷가 오름으로 묶었어요.', '확인 필요')
on conflict (id) do nothing;

insert into public.oreums (id, sort, img, name, area, lat, lng, h, t, lvl, fam, park, wc, bus, stairs, reserve, crowd, notice, constellation, description, tags, match, status) values
  ('sonji', 0, 'images/oreum-sonji.png', '손지오름', '동쪽', 33.47, 126.84, 80, 40, '쉬운 길', true, '입구 앞 · 30m', '주차장 옆', null, null, false, null, null, 'east-field', '들판이 넓게 보이는 낮은 오름이에요.', array['가족코스', '쉬운길', '능선', '한라산보기', '주차넉넉']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('yongnuni', 1, 'images/oreum-yongnuni.png', '용눈이오름', '동쪽', 33.46, 126.83, 88, 40, '쉬운 길', true, '입구 앞 · 80m', '주차장 옆', null, null, false, '주말 오전', '쉬었다가 다시 연 오름이에요. 정해진 길로만 걸어요.', 'east-field', '부드러운 능선을 따라 걷는 오름이에요.', array['가족코스', '쉬운길', '능선', '분화구', '사진명소', '붐빔주의', '휴식년알림']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('abu', 2, 'images/oreum-abu.png', '아부오름', '동쪽', 33.43, 126.77, 51, 30, '쉬운 길', true, '입구 앞 · 50m', '주차장 옆', null, null, false, null, null, 'east-field', '아이와 천천히 다녀오기 좋은 숨은 오름이에요.', array['가족코스', '쉬운길', '30분코스', '분화구', '사진명소']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [30, 60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('baekyak', 3, 'images/oreum-baekyak.png', '백약이오름', '동쪽', 33.43, 126.79, 132, 50, '보통 길', true, '입구 앞 · 20m', '입구 옆', null, '입구부터 나무 계단이 이어져요. 중간에 쉬어 갈 곳이 많아요.', false, null, null, 'east-field', '계단이 있지만 쉬어 갈 곳이 많아요.', array['가족코스', '계단', '분화구', '능선', '한라산보기', '주차넉넉']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('darangsi', 4, 'images/oreum-darangsi.png', '다랑쉬오름', '동쪽', 33.48, 126.82, 227, 70, '어려운 길', false, '입구 앞 · 40m', '주차장 옆', null, '지그재그로 가파른 길이 길게 이어져요.', false, '주말 오전', null, null, '가파른 길이 길어 아이와는 어려워요.', array['가파름', '분화구', '바다보기', '한라산보기', '사진명소', '유모차어려움', '붐빔주의']::text[], '{"ages": ["10+", "adult"], "walk": [120], "transport": ["car", "taxi"], "when": ["morning"], "rain": "avoid"}'::jsonb, '확인 필요'),
  ('geomun', 5, 'images/oreum-geomun.png', '거문오름', '동쪽', 33.45, 126.71, 112, 60, '보통 길', true, '탐방안내소', '안내소 안', null, '숲길에 오르막 계단 구간이 있어요.', true, null, '미리 예약하고, 정해진 시간에 해설사와 함께 들어가요.', null, '숲이 깊은 오름이에요. 예약하고 가요.', array['가족코스', '숲길', '그늘', '분화구', '계단', '예약']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["morning"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('akkeundarangsi', 6, 'images/oreum-akkeundarangsi.png', '아끈다랑쉬오름', '동쪽', 33.47, 126.82, 58, 30, '쉬운 길', true, '다랑쉬오름 주차장 · 300m', '다랑쉬오름 주차장', null, null, false, null, null, null, '다랑쉬오름 앞의 작은 오름이에요. 가을이면 분화구가 억새로 가득해요.', array['가족코스', '쉬운길', '30분코스', '분화구', '억새', '사진명소']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [30, 60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('jimibong', 7, 'images/oreum-jimibong.png', '지미봉', '동쪽', 33.5, 126.9, 160, 60, '어려운 길', false, '입구 앞 · 작음', null, 15, '짧지만 아주 가파른 계단길이에요.', false, null, null, null, '정상에서 성산일출봉과 우도가 한눈에 보이는 바닷가 오름이에요.', array['가파름', '계단', '바다보기', '해돋이', '사진명소', '유모차어려움', '버스가능']::text[], '{"ages": ["10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning"], "rain": "avoid"}'::jsonb, '확인 필요'),
  ('nopeun', 8, 'images/oreum-nopeun.png', '높은오름', '동쪽', 33.44, 126.76, 175, 70, '어려운 길', false, '길가 · 작음', null, null, '풀숲 사이 가파른 흙길이 이어져요.', false, null, null, null, '이름처럼 동쪽 들판에서 높은 편인 오름이에요. 사람이 적어요.', array['가파름', '한라산보기', '분화구', '유모차어려움']::text[], '{"ages": ["10+", "adult"], "walk": [120], "transport": ["car", "taxi"], "when": ["morning"], "rain": "avoid"}'::jsonb, '확인 필요'),
  ('ttarabi', 9, 'images/oreum-ttarabi.png', '따라비오름', '동쪽', 33.39, 126.73, 107, 50, '보통 길', true, '입구 앞 · 50m', '주차장 옆', null, '올라가는 첫 구간에 계단이 있어요.', false, '가을 주말', null, null, '분화구가 여러 개 이어진 오름이에요. 가을 억새가 아름다워요.', array['가족코스', '계단', '분화구', '능선', '억새', '사진명소', '붐빔주의']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('keunsasumi', 10, 'images/oreum-keunsasumi.png', '큰사슴이오름', '동쪽', 33.4, 126.75, 125, 60, '보통 길', true, '갑마장길 주차장 · 200m', '주차장 옆', null, '나무 계단이 길게 있어요.', false, null, null, null, '넓은 들판과 풍력 발전기가 내려다보이는 오름이에요.', array['가족코스', '계단', '능선', '억새', '한라산보기']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('sarabong', 11, 'images/oreum-sarabong.png', '사라봉', '제주시', 33.52, 126.55, 98, 30, '쉬운 길', true, '공원 주차장 · 100m', '공원 안', 5, '포장된 길과 낮은 계단이에요.', false, '해 질 때', null, 'sea-bridge', '시내에서 가까운 바닷가 오름이에요. 해 질 녘 바다가 아름다워요.', array['가족코스', '쉬운길', '30분코스', '바다보기', '해넘이', '시내가까움', '버스가능', '사진명소', '붐빔주의']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [30, 60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning", "afternoon"], "rain": "ok"}'::jsonb, '확인 필요'),
  ('byeoldobong', 12, 'images/oreum-byeoldobong.png', '별도봉', '제주시', 33.52, 126.56, 100, 40, '쉬운 길', true, '사라봉 공원 주차장 · 300m', '사라봉 공원 안', 10, null, false, null, '바다 쪽 절벽 둘레길은 난간 안쪽으로만 걸어요.', 'sea-bridge', '사라봉과 이어진 오름이에요. 바다를 따라 둘레길을 걸어요.', array['가족코스', '쉬운길', '바다보기', '시내가까움', '버스가능']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('wondangbong', 13, 'images/oreum-wondangbong.png', '원당봉', '제주시', 33.53, 126.61, 120, 40, '보통 길', true, '입구 앞 · 50m', '입구 옆', 10, '포장된 오르막이 이어져요.', false, null, null, 'sea-bridge', '바닷가 마을 뒤에 솟은 오름이에요. 정상 둘레를 따라 바다가 보여요.', array['가족코스', '분화구', '바다보기', '해돋이', '시내가까움', '버스가능']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning", "afternoon"], "rain": "ok"}'::jsonb, '확인 필요'),
  ('dodubong', 14, 'images/oreum-dodubong.png', '도두봉', '제주시', 33.51, 126.47, 55, 20, '쉬운 길', true, '입구 앞 · 50m', '입구 옆', 10, '짧은 나무 계단이에요.', false, '해 질 때', null, 'sea-bridge', '공항 옆 작은 오름이에요. 비행기가 뜨고 내리는 모습이 보여요.', array['가족코스', '쉬운길', '30분코스', '바다보기', '해넘이', '시내가까움', '버스가능', '사진명소', '붐빔주의']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [30, 60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning", "afternoon"], "rain": "ok"}'::jsonb, '확인 필요'),
  ('saebyeol', 15, 'images/oreum-saebyeol.png', '새별오름', '서쪽', 33.37, 126.36, 119, 50, '보통 길', true, '넓은 주차장 · 100m', '주차장 옆', null, '앞쪽 길은 짧지만 가팔라요. 뒤쪽 길이 더 완만해요.', false, '주말 오후, 3월 들불 축제', null, null, '가을 억새와 해넘이로 이름난 서쪽 오름이에요.', array['가족코스', '억새', '해넘이', '능선', '사진명소', '주차넉넉', '붐빔주의']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["morning"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('geumoreum', 16, 'images/oreum-geumoreum.png', '금오름', '서쪽', 33.36, 126.3, 178, 50, '보통 길', true, '입구 앞 · 50m', '입구 옆', null, '포장된 오르막길이라 계단은 적지만 경사가 있어요.', false, '해 질 때', null, null, '정상 분화구에 작은 연못이 있는 오름이에요.', array['가족코스', '분화구', '해넘이', '바다보기', '사진명소', '붐빔주의']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('nokkome', 17, 'images/oreum-nokkome.png', '노꼬메오름', '서쪽', 33.4, 126.38, 234, 100, '어려운 길', false, '탐방로 주차장 · 1km', '주차장', null, '긴 숲길 뒤로 가파른 계단이 이어져요.', false, null, null, null, '숲길을 지나 오르는 높은 오름이에요. 정상에서 한라산이 가까이 보여요.', array['가파름', '계단', '숲길', '한라산보기', '유모차어려움']::text[], '{"ages": ["10+", "adult"], "walk": [120], "transport": ["car", "taxi"], "when": ["morning"], "rain": "avoid"}'::jsonb, '확인 필요'),
  ('jeoji', 18, 'images/oreum-jeoji.png', '저지오름', '서쪽', 33.34, 126.27, 104, 60, '쉬운 길', true, '마을 주차장 · 100m', '주차장 옆', 15, '정상 전망대 앞 짧은 계단만 있어요.', false, null, null, null, '나무 그늘이 짙은 숲길로 둘러싸인 오름이에요. 여름에도 걷기 좋아요.', array['가족코스', '쉬운길', '숲길', '그늘', '분화구', '버스가능']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning", "afternoon"], "rain": "ok"}'::jsonb, '확인 필요'),
  ('gogeunsan', 19, 'images/oreum-gogeunsan.png', '고근산', '서귀포', 33.27, 126.53, 171, 60, '보통 길', true, '입구 앞 · 50m', '입구 옆', 10, '나무 계단이 꾸준히 이어져요.', false, null, null, null, '서귀포 시내 뒤 오름이에요. 바다와 섬, 한라산이 함께 보여요.', array['가족코스', '계단', '분화구', '바다보기', '한라산보기', '시내가까움', '버스가능']::text[], '{"ages": ["7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('gunsan', 20, 'images/oreum-gunsan.png', '군산오름', '서귀포', 33.25, 126.37, 280, 30, '쉬운 길', true, '정상 아래 · 좁은 길 끝', null, null, '정상 아래까지 차로 가고, 짧은 계단만 올라요. 가는 차길이 좁아요.', false, '해 뜰 때', '가는 길이 좁아 큰 차는 조심해요.', null, '차로 거의 정상까지 갈 수 있는 오름이에요. 남쪽 바다와 섬이 넓게 보여요.', array['가족코스', '쉬운길', '30분코스', '바다보기', '한라산보기', '해돋이', '사진명소', '붐빔주의']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [30, 60, 120], "transport": ["car", "taxi"], "when": ["morning", "afternoon"], "rain": "careful"}'::jsonb, '확인 필요'),
  ('mulyeongari', 21, 'images/oreum-mulyeongari.png', '물영아리오름', '서귀포', 33.37, 126.69, 128, 70, '어려운 길', false, '입구 앞 · 50m', '입구 옆', null, '정상 분화구까지 가파른 계단이 아주 많아요.', false, null, '분화구 습지는 보호 구역이라 정해진 데크로만 봐요.', null, '분화구에 습지가 있는 오름이에요. 숲과 계단이 이어져요.', array['가파름', '계단', '숲길', '그늘', '분화구', '유모차어려움']::text[], '{"ages": ["10+", "adult"], "walk": [120], "transport": ["car", "taxi"], "when": ["morning"], "rain": "avoid"}'::jsonb, '확인 필요'),
  ('songaksan', 22, 'images/oreum-songaksan.png', '송악산', '서귀포', 33.21, 126.29, 99, 60, '쉬운 길', true, '넓은 주차장 · 50m', '주차장 옆', 5, null, false, '주말 오후', '정상 쪽은 쉬는 기간이라 막혀 있을 수 있어요. 바다 둘레길을 걸어요.', null, '바다를 따라 둘레길을 걷는 오름이에요. 산방산과 형제섬이 보여요.', array['가족코스', '쉬운길', '바다보기', '사진명소', '주차넉넉', '버스가능', '붐빔주의', '휴식년알림']::text[], '{"ages": ["4-6", "7-9", "10+", "adult"], "walk": [60, 120], "transport": ["car", "taxi", "bus"], "when": ["morning"], "rain": "careful"}'::jsonb, '확인 필요')
on conflict (id) do nothing;

-- 확인: select count(*) from public.oreums;  -- 23
