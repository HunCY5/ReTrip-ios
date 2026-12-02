-- 메인 화면 앨범 카드 조회 뷰에서 음악이 없는 앨범 제외
-- - 처음 생성한 음악이 실패한 앨범(실패 + 음악 파일 없음)은 목록에서 숨김 (단건 조회로는 계속 읽을 수 있음)
-- - 음악 생성 요청 전 단계에서 멈춘 앨범(음악 행 없음)도 숨김
-- - 재생성이 실패한 앨범은 이전 음악 파일이 남아 있으므로 계속 노출

create or replace view public.album_card_view
with (security_invoker = true)
as
select
  album.id,
  album.member_id,
  album.title,
  album.region,
  album.travel_start_date,
  album.travel_end_date,
  album.cover_image_path,
  album.created_at,
  image_stats.log_image_count,
  coalesce(preview.image_paths, '{}') as preview_log_image_paths
from public.album
join public.album_music on album_music.album_id = album.id
-- 앨범 전체 로그 이미지 수 (+N 배지)
left join lateral (
  select count(*)::integer as log_image_count
  from public.album_log_image
  join public.album_log on album_log.id = album_log_image.album_log_id
  where album_log.album_id = album.id
) as image_stats on true
-- 최근 추가된 로그 이미지 최대 3장 (카드 미리보기)
left join lateral (
  select array_agg(recent.image_path order by recent.id desc) as image_paths
  from (
    select album_log_image.id, album_log_image.image_path
    from public.album_log_image
    join public.album_log on album_log.id = album_log_image.album_log_id
    where album_log.album_id = album.id
    order by album_log_image.id desc
    limit 3
  ) as recent
) as preview on true
where album_music.status <> 'FAILED' or album_music.music_path is not null;
