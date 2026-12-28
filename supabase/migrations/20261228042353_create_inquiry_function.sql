-- 문의 저장 함수: 하루 문의 횟수 확인과 저장을 한 번에 처리하고 문의 번호 반환
-- - 로그인한 회원 본인의 문의로만 저장
-- - 같은 회원의 요청은 회원 행을 잠가 한 건씩 처리하므로, 동시에 보내도 하루 문의 횟수를 넘지 않음
-- - 횟수를 넘으면 예외 발생 (오류 코드 PT429 -> HTTP 429)
-- - security definer: 앱에 테이블 권한이 없으므로 함수 권한으로 저장하고, 본인 여부는 함수에서 직접 확인
create function public.create_inquiry(
  p_category public.inquiry_category,
  p_reply_email text,
  p_content text,
  p_app_version text,
  p_os_version text,
  p_device_model text
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  -- 회원당 최근 24시간 동안 보낼 수 있는 문의 수
  max_inquiries_per_day constant integer := 10;
  current_member_id uuid;
  recent_count integer;
  new_inquiry_id bigint;
begin
  -- 다른 테이블에서 이 회원을 참조하는 저장은 막지 않는 잠금 사용
  select id into current_member_id
  from public.member
  where id = (select auth.uid())
  for no key update;

  if current_member_id is null then
    raise exception 'member not found' using errcode = 'no_data_found';
  end if;

  select count(*) into recent_count
  from public.inquiry
  where member_id = current_member_id
    and created_at > now() - interval '24 hours';

  if recent_count >= max_inquiries_per_day then
    raise exception 'inquiry limit exceeded (max %)', max_inquiries_per_day
      using errcode = 'PT429';
  end if;

  insert into public.inquiry (
    member_id, category, reply_email, content, app_version, os_version, device_model
  )
  values (
    current_member_id, p_category, p_reply_email, p_content, p_app_version, p_os_version, p_device_model
  )
  returning id into new_inquiry_id;

  return new_inquiry_id;
end;
$$;

-- 로그인한 회원만 호출 가능
revoke execute on function public.create_inquiry(public.inquiry_category, text, text, text, text, text) from public, anon;
grant execute on function public.create_inquiry(public.inquiry_category, text, text, text, text, text) to authenticated;
