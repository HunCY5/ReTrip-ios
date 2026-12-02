-- 오래 멈춘 음악 생성 상태 정리
-- 생성 처리가 중간에 끊기거나 Suno 완료 콜백이 오지 않으면 음악이 생성 중(CREATING)에 남아 재생성 요청이 계속 거절됨
-- 마지막 갱신 후 기준 시간이 지난 생성 중 음악을 실패로 바꿔 앱에 실패를 표시하고 다시 생성할 수 있게 함
-- 실패로 바뀐 뒤 늦게 도착한 완료 콜백은 그대로 완료로 반영됨

create extension if not exists pg_cron with schema pg_catalog;

-- 생성 중으로 15분 넘게 갱신이 없는 음악을 실패로 반영
create function public.fail_stale_music_creation()
returns void
language sql
set search_path = ''
as $$
  update public.album_music
  set status = 'FAILED'
  where status = 'CREATING'
    and updated_at < now() - interval '15 minutes';
$$;

-- 예약 작업 전용: 앱(anon·authenticated)에서 호출하지 못하게 함
revoke execute on function public.fail_stale_music_creation() from public, anon, authenticated;

-- 5분마다 실행
select cron.schedule(
  'fail-stale-music-creation',
  '*/5 * * * *',
  'select public.fail_stale_music_creation()'
);
