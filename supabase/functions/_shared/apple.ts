// Sign in with Apple 토큰 해지
// - 앱이 재인증으로 받은 인증 코드를 Apple 토큰으로 교환한 뒤 해지
// - Apple 요청 인증은 Sign in with Apple 키(ES256)로 서명한 client secret JWT 사용
// - 다른 Apple 계정으로 재인증한 경우 해지하지 않도록 토큰의 계정(sub)을 확인

import { decodeBase64 } from "jsr:@std/encoding@1/base64";
import {
  decodeBase64Url,
  encodeBase64Url,
} from "jsr:@std/encoding@1/base64url";

const APPLE_AUDIENCE = "https://appleid.apple.com";
const APPLE_TOKEN_URL = "https://appleid.apple.com/auth/token";
const APPLE_REVOKE_URL = "https://appleid.apple.com/auth/revoke";
const AUTHORIZATION_CODE_GRANT_TYPE = "authorization_code";
const REFRESH_TOKEN_TYPE_HINT = "refresh_token";
const ACCESS_TOKEN_TYPE_HINT = "access_token";
// 요청 한 번에만 쓰므로 짧게 발급 (Apple 허용 최대 6개월)
const CLIENT_SECRET_LIFETIME_SECONDS = 300;
const REQUEST_TIMEOUT_MS = 10_000;
const PEM_HEADER = "-----BEGIN PRIVATE KEY-----";
const PEM_FOOTER = "-----END PRIVATE KEY-----";
const CLIENT_ID_SEPARATOR = ",";
const JWT_SEGMENT_COUNT = 3;

export interface AppleSignInConfig {
  teamId: string;
  keyId: string;
  // Sign in with Apple 키(.p8) 내용
  privateKey: string;
  // 토큰 해지를 허용할 앱 번들 ID
  allowedClientIds: string[];
}

export interface AppleTokens {
  // 해지할 토큰과 종류 (refresh token 우선)
  token: string;
  tokenTypeHint: string;
  // 토큰을 받은 Apple 계정 식별자
  subject: string | null;
}

// 요청 값 문제(400)와 Apple 응답 문제(502) 구분
export type AppleRevokeErrorKind = "invalidRequest" | "upstream";

export class AppleRevokeError extends Error {
  constructor(readonly kind: AppleRevokeErrorKind, message: string) {
    super(message);
    this.name = "AppleRevokeError";
  }
}

// MARK: - Config

// 쉼표로 구분한 번들 ID 목록
export function parseAllowedClientIds(value: string): string[] {
  return value
    .split(CLIENT_ID_SEPARATOR)
    .map((clientId) => clientId.trim())
    .filter((clientId) => clientId.length > 0);
}

// MARK: - Client Secret

// client secret JWT 내용
export function buildClientSecretClaims(
  config: AppleSignInConfig,
  clientId: string,
  nowSeconds: number,
): Record<string, string | number> {
  return {
    iss: config.teamId,
    iat: nowSeconds,
    exp: nowSeconds + CLIENT_SECRET_LIFETIME_SECONDS,
    aud: APPLE_AUDIENCE,
    sub: clientId,
  };
}

// Sign in with Apple 키(ES256)로 서명한 client secret
export async function createClientSecret(
  config: AppleSignInConfig,
  clientId: string,
  nowSeconds: number,
): Promise<string> {
  const encoder = new TextEncoder();
  const header = encodeBase64Url(
    encoder.encode(JSON.stringify({ alg: "ES256", kid: config.keyId })),
  );
  const claims = encodeBase64Url(
    encoder.encode(
      JSON.stringify(buildClientSecretClaims(config, clientId, nowSeconds)),
    ),
  );
  const unsigned = `${header}.${claims}`;
  const key = await importPrivateKey(config.privateKey);
  // WebCrypto ECDSA 서명은 JWT가 요구하는 r||s 형식으로 반환됨
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    encoder.encode(unsigned),
  );
  return `${unsigned}.${encodeBase64Url(new Uint8Array(signature))}`;
}

// MARK: - Request Body

// 인증 코드 → 토큰 교환 요청 본문
export function buildTokenRequestBody(
  clientId: string,
  clientSecret: string,
  authorizationCode: string,
): URLSearchParams {
  return new URLSearchParams({
    client_id: clientId,
    client_secret: clientSecret,
    code: authorizationCode,
    grant_type: AUTHORIZATION_CODE_GRANT_TYPE,
  });
}

// 토큰 해지 요청 본문
export function buildRevokeRequestBody(
  clientId: string,
  clientSecret: string,
  tokens: AppleTokens,
): URLSearchParams {
  return new URLSearchParams({
    client_id: clientId,
    client_secret: clientSecret,
    token: tokens.token,
    token_type_hint: tokens.tokenTypeHint,
  });
}

// MARK: - Response

// 토큰 교환 응답에서 해지할 토큰과 계정 식별자 추출
// - id_token은 Apple에서 직접 받은 값이므로 서명 검증 없이 계정 식별자만 읽음
export function parseTokenResponse(body: unknown): AppleTokens | null {
  const record = body as Record<string, unknown> | null;
  const refreshToken = record?.["refresh_token"];
  const accessToken = record?.["access_token"];
  const idToken = record?.["id_token"];
  const subject = typeof idToken === "string"
    ? decodeIdTokenSubject(idToken)
    : null;

  if (typeof refreshToken === "string" && refreshToken) {
    return {
      token: refreshToken,
      tokenTypeHint: REFRESH_TOKEN_TYPE_HINT,
      subject,
    };
  }
  if (typeof accessToken === "string" && accessToken) {
    return {
      token: accessToken,
      tokenTypeHint: ACCESS_TOKEN_TYPE_HINT,
      subject,
    };
  }
  return null;
}

// id_token 내용의 계정 식별자(sub)
export function decodeIdTokenSubject(idToken: string): string | null {
  const segments = idToken.split(".");
  if (segments.length !== JWT_SEGMENT_COUNT) {
    return null;
  }
  try {
    const payload = JSON.parse(
      new TextDecoder().decode(decodeBase64Url(segments[1])),
    ) as Record<string, unknown>;
    const subject = payload["sub"];
    return typeof subject === "string" && subject ? subject : null;
  } catch {
    return null;
  }
}

// MARK: - Revoke

// 인증 코드로 토큰을 받아 해지
// - expectedSubject: 회원에 연결된 Apple 계정 식별자 (다르면 해지하지 않음)
export async function revokeAppleToken(
  config: AppleSignInConfig,
  request: {
    clientId: string;
    authorizationCode: string;
    expectedSubject: string;
  },
): Promise<void> {
  if (!config.allowedClientIds.includes(request.clientId)) {
    throw new AppleRevokeError("invalidRequest", "Client id not allowed");
  }

  const nowSeconds = Math.floor(Date.now() / 1_000);
  const clientSecret = await createClientSecret(
    config,
    request.clientId,
    nowSeconds,
  );

  const tokenResponse = await postForm(
    APPLE_TOKEN_URL,
    buildTokenRequestBody(
      request.clientId,
      clientSecret,
      request.authorizationCode,
    ),
  );
  if (!tokenResponse.ok) {
    const detail = await tokenResponse.text().catch(() => "");
    throw new AppleRevokeError(
      "upstream",
      `Apple token request failed: ${tokenResponse.status} ${detail}`,
    );
  }
  const tokens = parseTokenResponse(
    await tokenResponse.json().catch(() => null),
  );
  if (!tokens) {
    throw new AppleRevokeError("upstream", "Invalid Apple token response");
  }
  if (tokens.subject !== request.expectedSubject) {
    throw new AppleRevokeError("invalidRequest", "Apple account mismatch");
  }

  const revokeResponse = await postForm(
    APPLE_REVOKE_URL,
    buildRevokeRequestBody(request.clientId, clientSecret, tokens),
  );
  if (!revokeResponse.ok) {
    const detail = await revokeResponse.text().catch(() => "");
    throw new AppleRevokeError(
      "upstream",
      `Apple revoke request failed: ${revokeResponse.status} ${detail}`,
    );
  }
  await revokeResponse.body?.cancel();
}

// MARK: - Private

async function postForm(
  url: string,
  body: URLSearchParams,
): Promise<Response> {
  try {
    return await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body,
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    });
  } catch (error) {
    throw new AppleRevokeError(
      "upstream",
      `Apple request failed: ${String(error)}`,
    );
  }
}

// .p8 내용(PKCS#8 PEM) 가져오기
// - secret에 줄바꿈이 "\n" 문자로 저장된 경우도 처리
async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const base64 = pem
    .replace(PEM_HEADER, "")
    .replace(PEM_FOOTER, "")
    .replace(/\\n/g, "")
    .replace(/\s/g, "");
  return await crypto.subtle.importKey(
    "pkcs8",
    decodeBase64(base64),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
}
