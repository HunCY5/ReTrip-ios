-- 영어 지원에 필요한 기기 언어, 재생성 실패 구분, 앨범 제목 길이 변경
-- - 언어를 보내지 않는 이전 버전 앱은 한국어로 처리

-- 푸시를 보낼 때 사용하는 기기의 앱 언어
alter table public.member_device
  add column language text not null default 'ko'
  constraint member_device_language_check check (language in ('ko', 'en'));

-- 음악 재생성 실패 알림 여부 (앱이 알림 종류에 맞는 문구를 앱 언어로 표시)
alter table public.alarm
  add column is_regeneration boolean not null default false;

-- 이미 저장된 재생성 실패 알림은 문구로 구분해 채움
update public.alarm
set is_regeneration = true
where alarm_type = 'FAILED'
  and title = '음악 재생성에 실패했습니다';

-- 영어 제목은 15자로 부족해 30자까지 허용
alter table public.album
  drop constraint album_title_check,
  add constraint album_title_check check (char_length(title) <= 30);

-- 오래 멈춘 음악 생성의 실패 알림에도 재생성 여부 저장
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
  insert into public.alarm (member_id, title, description, alarm_type, album_id, is_regeneration)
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
    failed.album_id,
    failed.music_path is not null
  from failed;
$$;
