-- 문의 테이블
-- 앱의 문의하기로 받은 내용을 저장하고, 운영자가 대시보드에서 확인한 뒤 이메일로 답장

-- 문의 유형 (앱의 문의 화면 선택지와 같은 값 사용)
create type public.inquiry_category as enum ('BUG', 'SUGGESTION', 'ETC');

create table public.inquiry (
  id bigint generated always as identity primary key,
  member_id uuid not null references public.member (id) on delete cascade,
  category public.inquiry_category not null,
  -- 답장받을 이메일 (회원 이메일과 다를 수 있음)
  reply_email text not null check (char_length(reply_email) between 3 and 254),
  content text not null check (char_length(content) <= 1000 and char_length(btrim(content)) > 0),
  -- 문의 확인에 필요한 앱·기기 정보
  app_version text not null check (char_length(app_version) between 1 and 50),
  os_version text not null check (char_length(os_version) between 1 and 50),
  device_model text not null check (char_length(device_model) between 1 and 50),
  created_at timestamptz not null default now()
);

-- 회원별 최근 문의 수 확인 (하루 문의 횟수 제한)
create index inquiry_member_id_created_at_idx on public.inquiry (member_id, created_at desc);

-- 앱에서 직접 접근할 수 없음 (저장은 문의 함수로만, 조회는 운영자만)
alter table public.inquiry enable row level security;
revoke all on public.inquiry from anon, authenticated;
