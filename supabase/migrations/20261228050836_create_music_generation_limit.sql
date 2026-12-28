-- 회원별 하루 음악 생성 횟수 제한
-- - 하루 기준은 한국 시간 자정, 처음 생성과 재생성을 같은 횟수로 계산
-- - 생성에 실패하면 요청한 날의 횟수로 돌려줌

-- 하루 제한값 (항상 한 행만 유지)
create table public.music_generation_policy (
  id boolean primary key default true check (id),
  -- 비어 있으면 무제한, 0이면 모든 생성 요청 거절
  daily_limit integer check (daily_limit >= 0),
  updated_at timestamptz not null default now()
);

create trigger music_generation_policy_set_updated_at
  before update on public.music_generation_policy
  for each row execute function public.set_updated_at();

-- 초기값: 무제한
insert into public.music_generation_policy (daily_limit) values (null);

-- 음악 생성 사용 기록 (생성·재생성 요청 1회당 1행)
create table public.music_generation_usage (
  id bigint generated always as identity primary key,
  member_id uuid not null references public.member (id) on delete cascade,
  -- 앨범을 삭제해도 사용한 횟수가 줄지 않도록 앨범과 연결하지 않고 번호만 보관
  album_id bigint not null,
  requested_at timestamptz not null default now(),
  -- 생성에 실패해 횟수를 돌려준 시각 (비어 있으면 사용한 횟수에 포함)
  refunded_at timestamptz
);

create index music_generation_usage_member_id_requested_at_idx
  on public.music_generation_usage (member_id, requested_at);
create index music_generation_usage_album_id_id_idx
  on public.music_generation_usage (album_id, id desc);

-- 앱에서 직접 접근할 수 없음 (변경은 서버와 운영자만, 조회는 아래 함수로만)
alter table public.music_generation_policy enable row level security;
alter table public.music_generation_usage enable row level security;
revoke all on public.music_generation_policy from anon, authenticated;
revoke all on public.music_generation_usage from anon, authenticated;

-- 회원이 오늘(한국 시간) 사용한 횟수
create function public.count_today_music_generations(p_member_id uuid)
returns integer
language sql
stable
set search_path = ''
as $$
  select count(*)::integer
  from public.music_generation_usage
  where member_id = p_member_id
    and refunded_at is null
    and requested_at >= date_trunc('day', now() at time zone 'Asia/Seoul') at time zone 'Asia/Seoul';
$$;

revoke execute on function public.count_today_music_generations(uuid) from public, anon, authenticated;

-- 음악 생성 시작: 횟수 확인, 차감, 음악 상태 저장을 한 번에 처리
-- - created: 처음 생성 시작, regenerated: 재생성 시작
-- - conflict: 이미 생성 중 (차감 없음), limited: 하루 횟수를 모두 사용 (차감 없음)
-- - 같은 회원의 요청은 회원 행을 잠가 한 건씩 처리하므로, 동시에 요청해도 제한을 넘지 않음
-- - 재생성이면 기존 행을 갱신하고 이전 음악 파일 경로는 완료 시 정리하도록 유지
create function public.start_music_generation(
  p_album_id bigint,
  p_member_id uuid,
  p_genre public.genre_type,
  p_with_lyrics boolean,
  p_vocal_gender public.vocal_gender
)
returns text
language plpgsql
set search_path = ''
as $$
declare
  current_status public.music_status;
  has_music boolean;
  max_per_day integer;
begin
  -- 다른 테이블에서 이 회원을 참조하는 저장은 막지 않는 잠금 사용
  perform 1 from public.member where id = p_member_id for no key update;
  if not found then
    raise exception 'member not found' using errcode = 'no_data_found';
  end if;

  select status into current_status
  from public.album_music
  where album_id = p_album_id
  for update;
  has_music := found;

  if has_music and current_status = 'CREATING' then
    return 'conflict';
  end if;

  select daily_limit into max_per_day from public.music_generation_policy;
  if max_per_day is not null
    and public.count_today_music_generations(p_member_id) >= max_per_day then
    return 'limited';
  end if;

  if has_music then
    update public.album_music
    set
      genre = p_genre,
      with_lyrics = p_with_lyrics,
      vocal_gender = p_vocal_gender,
      status = 'CREATING',
      task_id = null,
      lyrics = null
    where album_id = p_album_id;
  else
    insert into public.album_music (album_id, member_id, genre, with_lyrics, vocal_gender, status)
    values (p_album_id, p_member_id, p_genre, p_with_lyrics, p_vocal_gender, 'CREATING');
  end if;

  insert into public.music_generation_usage (member_id, album_id)
  values (p_member_id, p_album_id);

  return case when has_music then 'regenerated' else 'created' end;
end;
$$;

-- 음악 생성 처리(서비스 권한)에서만 호출
revoke execute on function public.start_music_generation(bigint, uuid, public.genre_type, boolean, public.vocal_gender)
  from public, anon, authenticated;
grant execute on function public.start_music_generation(bigint, uuid, public.genre_type, boolean, public.vocal_gender)
  to service_role;
grant execute on function public.count_today_music_generations(uuid) to service_role;

-- 음악 상태에 맞춰 횟수 돌려주기
-- - 실패로 바뀌면 그 앨범의 마지막 요청을 돌려주고, 실패 처리 뒤 늦게 완료되면 다시 사용한 것으로 계산
-- - 실패 처리 위치(분석·요청 실패, 실패 콜백, 오래 멈춘 생성 정리)와 관계없이 적용
create function public.sync_music_generation_refund()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.music_generation_usage
  set refunded_at = case when new.status = 'FAILED' then now() end
  where id = (
    select id from public.music_generation_usage
    where album_id = new.album_id
    order by id desc
    limit 1
  );
  return new;
end;
$$;

revoke execute on function public.sync_music_generation_refund() from public, anon, authenticated;

create trigger album_music_sync_generation_refund
  after update of status on public.album_music
  for each row
  when (
    (old.status = 'CREATING' and new.status = 'FAILED')
    or (old.status = 'FAILED' and new.status = 'COMPLETED')
  )
  execute function public.sync_music_generation_refund();

-- 로그인한 회원 본인의 오늘 음악 생성 횟수
-- - daily_limit이 null이면 무제한
-- - security definer: 앱에 테이블 권한이 없으므로 함수 권한으로 본인 기록만 집계
create function public.get_my_music_quota()
returns json
language sql
stable
security definer
set search_path = ''
as $$
  select json_build_object(
    'daily_limit', (select daily_limit from public.music_generation_policy),
    'used_count', public.count_today_music_generations((select auth.uid()))
  );
$$;

-- 로그인한 회원만 호출 가능
revoke execute on function public.get_my_music_quota() from public, anon;
grant execute on function public.get_my_music_quota() to authenticated;
