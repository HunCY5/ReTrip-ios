// 회원 탈퇴 요청 본문 검증
// - Apple 로그인 회원만 재인증으로 받은 인증 코드와 앱 번들 ID를 보냄 (카카오 회원은 본문 없음)

export interface AppleRevokeRequest {
  authorizationCode: string;
  clientId: string;
}

// 인증 코드와 번들 ID가 모두 있으면 값 반환, 아니면 null
export function parseAppleRevokeRequest(
  body: unknown,
): AppleRevokeRequest | null {
  const { authorizationCode, clientId } = (body ?? {}) as Record<
    string,
    unknown
  >;
  if (typeof authorizationCode !== "string" || !authorizationCode.trim()) {
    return null;
  }
  if (typeof clientId !== "string" || !clientId.trim()) {
    return null;
  }
  return {
    authorizationCode: authorizationCode.trim(),
    clientId: clientId.trim(),
  };
}
