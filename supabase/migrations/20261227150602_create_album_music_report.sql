-- AI 음악 신고 테이블과 신고 저장 함수

-- 신고 사유 (앱의 신고 화면 선택지와 같은 값 사용)
create type public.music_report_reason as enum ('INAPPROPRIATE_LYRICS', 'COPYRIGHT', 'ETC');

-- AI 음악 신고 (운영자가 대시보드에서 확인)
-- 재생성하면 이전 가사와 음악 파일이 사라지므로 신고한 시점의 가사와 파일 경로를 함께 보관
create table public.album_music_report (
  id bigint generated always as identity primary key,
  member_id uuid not null references public.member (id) on delete cascade,
  -- 앨범이 삭제되어도 신고 내역은 유지
  album_id bigint references public.album (id) on delete set null,
  -- 음악마다 파일 경로가 다르므로 같은 음악의 신고를 한 건으로 유지하는 기준으로 사용
  music_path text not null unique,
  -- 연주곡이거나 신고한 음악의 가사인지 확실하지 않으면 비어 있음
  lyrics text,
  reason public.music_report_reason not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index album_music_report_member_id_idx on public.album_music_report (member_id);
create index album_music_report_album_id_idx on public.album_music_report (album_id);

create trigger album_music_report_set_updated_at
  before update on public.album_music_report
  for each row execute function public.set_updated_at();

-- 앱에서 직접 접근할 수 없음 (저장은 아래 함수로만, 조회는 운영자만)
alter table public.album_music_report enable row level security;
revoke all on public.album_music_report from anon, authenticated;

-- 신고 저장: 신고 번호와 새로 저장된 신고인지 반환
-- - 본인 앨범의 음악만 신고 가능, 신고할 음악이 없으면 예외 발생
-- - 같은 음악을 다시 신고하면 기존 신고의 사유만 변경
-- - 재생성에 실패해 이전 음악이 남은 경우 저장된 가사가 이전 음악의 것이 아닐 수 있어 완료된 음악의 가사만 보관
-- - security definer: 앱에 테이블 권한이 없으므로 함수 권한으로 저장하고, 본인 여부는 함수에서 직접 확인
create function public.report_album_music(
  p_album_id bigint,
  p_reason public.music_report_reason
)
returns table (report_id bigint, is_new boolean)
language plpgsql
security definer
set search_path = ''
as $$
begin
  return query
  insert into public.album_music_report as report (member_id, album_id, music_path, lyrics, reason)
  select
    music.member_id,
    music.album_id,
    music.music_path,
    case when music.status = 'COMPLETED' then music.lyrics end,
    p_reason
  from public.album_music as music
  where music.album_id = p_album_id
    and music.member_id = (select auth.uid())
    and music.music_path is not null
  on conflict (music_path) do update set reason = excluded.reason
  -- xmax가 0이면 새로 추가된 행, 아니면 기존 행을 변경한 결과
  returning report.id, report.xmax = 0;

  if not found then
    raise exception 'reportable music not found (album id %)', p_album_id
      using errcode = 'no_data_found';
  end if;
end;
$$;

-- 로그인한 회원만 호출 가능
revoke execute on function public.report_album_music(bigint, public.music_report_reason) from public, anon;
grant execute on function public.report_album_music(bigint, public.music_report_reason) to authenticated;
