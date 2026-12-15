// Edge Function용 Supabase 클라이언트와 환경변수
// - 사용자 클라이언트: 호출한 회원의 권한(RLS)으로 조회
// - 관리 클라이언트: 서비스 권한으로 앨범 음악 상태·파일 반영 (RLS 미적용)
// - 새 API 키(JSON의 default 항목)를 우선 사용하고, 없으면 기존 키 사용

import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";

const DEFAULT_KEY_NAME = "default";

export function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) {
    throw new Error(`Missing environment variable: ${name}`);
  }
  return value;
}

// 호출한 회원의 로그인 토큰으로 요청하는 클라이언트
export function createUserClient(authorization: string): SupabaseClient {
  return createClient(
    requireEnv("SUPABASE_URL"),
    resolveKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY"),
    {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    },
  );
}

// 서비스 권한 클라이언트
export function createAdminClient(): SupabaseClient {
  return createClient(
    requireEnv("SUPABASE_URL"),
    resolveKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY"),
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
}

// MARK: - Private

function resolveKey(keysEnvName: string, legacyEnvName: string): string {
  const keys = Deno.env.get(keysEnvName);
  if (keys) {
    const parsed = JSON.parse(keys) as Record<string, unknown>;
    const key = parsed[DEFAULT_KEY_NAME];
    if (typeof key === "string" && key) {
      return key;
    }
  }
  return requireEnv(legacyEnvName);
}
