-- 오름 별자리 — 늦게 보낸 별도 켠 날이 맞게 (2026-12-22)
-- 2026-12-22_stars.sql을 이미 실행한 프로젝트에 더해요. SQL Editor에 통째로 붙여 넣고 한 번 실행해요 (다시 실행해도 돼요).
-- 저장된 별은 바뀌지 않아요. 실행 전에도 앱은 되지만, 늦게 보낸 별의 켠 날이 보낸 날로 남아요.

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

-- 확인: true가 나오면 돼요
select pg_get_functiondef('public.stars_before_insert()'::regprocedure) like '%30 days%' as ok;
