-- 오름 별자리 — 켠 별 저장 (2026-12-22)
-- 이미 schema.sql을 실행한 프로젝트에 더하는 파일이에요. SQL Editor에 통째로 붙여 넣고 한 번 실행해요 (다시 실행해도 돼요).
-- 같은 내용이 schema.sql에도 들어 있어요.

-- ---------- 2-1. 켠 별 ----------
-- 한 사람이 오름 하나에 별 하나. 언제·누구 별인지는 서버가 정해요 (보낸 값은 무시).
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
  new.lit_at := now();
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

-- ---------- 저장소와 달랐던 오름 값 2개 맞추기 ----------
update public.oreums set area = '동쪽' where id = 'geomun' and area <> '동쪽';
update public.oreums set match = jsonb_set(match, '{transport}', '["car","taxi","bus"]')
  where id = 'songaksan' and not (match->'transport') ? 'bus';

-- 확인: 첫 줄은 0 이상의 숫자, 둘째는 동쪽, 셋째는 true가 나오면 돼요
select (select count(*) from public.stars) as stars,
       (select area from public.oreums where id = 'geomun') as geomun_area,
       (select (match->'transport') ? 'bus' from public.oreums where id = 'songaksan') as songaksan_bus;
