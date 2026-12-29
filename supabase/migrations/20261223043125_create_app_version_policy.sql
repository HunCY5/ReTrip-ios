-- 앱 최소 지원 버전 설정
-- 현재 앱 버전이 minimum_version보다 낮으면 앱에서 사용을 막고 업데이트를 안내
-- 앱 번들 ID별로 관리해 개발용 앱의 값이 배포용 앱 사용자에게 영향을 주지 않음

create table public.app_version_policy (
  bundle_id text primary key,
  -- 숫자와 점으로 된 버전만 허용 (예: 1.0.10)
  minimum_version text not null
    check (minimum_version ~ '^[0-9]{1,6}(\.[0-9]{1,6}){0,2}$'),
  updated_at timestamptz not null default now()
);

-- 로그인 전에도 확인할 수 있도록 조회만 허용 (변경은 운영자가 대시보드에서만 가능)
alter table public.app_version_policy enable row level security;

revoke all on public.app_version_policy from anon, authenticated;
grant select on public.app_version_policy to anon, authenticated;

create policy "app_version_policy_select_all" on public.app_version_policy
  for select to anon, authenticated
  using (true);

-- 초기값: 모든 버전 사용 가능
insert into public.app_version_policy (bundle_id, minimum_version) values
  ('com.swyp.VibeTrip', '1.0.0'),
  ('com.swyp.VibeTrip.dev', '1.0.0');
