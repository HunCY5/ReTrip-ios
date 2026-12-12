-- 오래 멈춘 음악 생성을 실패로 바꿀 때 실패 알림도 저장
-- - 예약 작업은 푸시를 보내지 않고 알림 목록에만 남김 (앱이 켜져 있으면 폴링으로 실패 확인)
-- - 이전 음악 파일이 있으면 재생성 실패, 없으면 처음 생성 실패 문구로 저장

create or replace function public.fail_stale_music_creation()
returns void
language sql
set search_path = ''
as $$
  with failed as (
    update public.album_music
    set status = 'FAILED'
    where status = 'CREATING'
      and updated_at < now() - interval '15 minutes'
    returning album_id, member_id, music_path
  )
  insert into public.alarm (member_id, title, description, alarm_type, album_id)
  select
    failed.member_id,
    case
      when failed.music_path is null then '앨범 생성에 실패했습니다'
      else '음악 재생성에 실패했습니다'
    end,
    case
      when failed.music_path is null then '앨범 만들기를 다시 시도해 주세요.'
      else '이전 음악은 그대로 들을 수 있어요. 앨범 수정에서 다시 시도해 주세요.'
    end,
    'FAILED'::public.alarm_type,
    failed.album_id
  from failed;
$$;
