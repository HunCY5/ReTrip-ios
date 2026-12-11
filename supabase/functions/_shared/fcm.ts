// FCM(HTTP v1) 푸시 발송
// - Firebase 서비스 계정 키로 서명한 JWT를 Google OAuth 접근 토큰으로 바꿔 인증
// - 앱은 data의 payload(JSON 문자열)를 해석하므로 같은 형식으로 전달
// - 더 이상 쓸 수 없는 기기 토큰 응답은 따로 구분해 기기 등록 정리에 사용

import { decodeBase64 } from "jsr:@std/encoding@1/base64";
import { encodeBase64Url } from "jsr:@std/encoding@1/base64url";

const GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token";
const FCM_SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const JWT_BEARER_GRANT_TYPE = "urn:ietf:params:oauth:grant-type:jwt-bearer";
// Google이 허용하는 최대 유효 시간
const JWT_LIFETIME_SECONDS = 3_600;
// 만료 직전 토큰을 쓰지 않도록 남겨 두는 여유 시간
const ACCESS_TOKEN_REFRESH_MARGIN_SECONDS = 60;
const REQUEST_TIMEOUT_MS = 10_000;
const PEM_HEADER = "-----BEGIN PRIVATE KEY-----";
const PEM_FOOTER = "-----END PRIVATE KEY-----";
// 기기 토큰이 만료·삭제된 경우의 FCM 오류 코드
const UNREGISTERED_ERROR_CODE = "UNREGISTERED";
const INVALID_ARGUMENT_ERROR_CODE = "INVALID_ARGUMENT";
const INVALID_TOKEN_MESSAGE_KEYWORD = "registration token";

export interface ServiceAccount {
  projectId: string;
  clientEmail: string;
  privateKey: string;
}

export interface PushContent {
  title: string;
  body: string;
  // 앱이 해석하는 푸시 데이터 (data.payload에 JSON 문자열로 전달)
  payload: Record<string, unknown>;
}

export type FcmSendResult = "sent" | "invalidToken" | "failed";

// MARK: - Service Account

// 서비스 계정 키(JSON 문자열)에서 필요한 값만 꺼냄
export function parseServiceAccount(json: string): ServiceAccount {
  const parsed = JSON.parse(json) as Record<string, unknown>;
  const projectId = parsed["project_id"];
  const clientEmail = parsed["client_email"];
  const privateKey = parsed["private_key"];
  if (
    typeof projectId !== "string" || !projectId ||
    typeof clientEmail !== "string" || !clientEmail ||
    typeof privateKey !== "string" || !privateKey
  ) {
    throw new Error("Invalid Firebase service account");
  }
  return { projectId, clientEmail, privateKey };
}

// MARK: - Access Token

// 접근 토큰 요청용 JWT 내용
export function buildJwtClaims(
  account: ServiceAccount,
  nowSeconds: number,
): Record<string, string | number> {
  return {
    iss: account.clientEmail,
    scope: FCM_SCOPE,
    aud: GOOGLE_TOKEN_URL,
    iat: nowSeconds,
    exp: nowSeconds + JWT_LIFETIME_SECONDS,
  };
}

// 서비스 계정 개인 키(RS256)로 서명한 JWT
export async function createSignedJwt(
  account: ServiceAccount,
  nowSeconds: number,
): Promise<string> {
  const encoder = new TextEncoder();
  const header = encodeBase64Url(
    encoder.encode(JSON.stringify({ alg: "RS256", typ: "JWT" })),
  );
  const claims = encodeBase64Url(
    encoder.encode(JSON.stringify(buildJwtClaims(account, nowSeconds))),
  );
  const unsigned = `${header}.${claims}`;
  const key = await importPrivateKey(account.privateKey);
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    encoder.encode(unsigned),
  );
  return `${unsigned}.${encodeBase64Url(new Uint8Array(signature))}`;
}

interface CachedAccessToken {
  value: string;
  expiresAtSeconds: number;
}

// 함수 인스턴스가 살아 있는 동안 접근 토큰 재사용
let cachedAccessToken: CachedAccessToken | null = null;

export async function fetchAccessToken(
  account: ServiceAccount,
): Promise<string> {
  const nowSeconds = Math.floor(Date.now() / 1_000);
  if (
    cachedAccessToken &&
    cachedAccessToken.expiresAtSeconds - ACCESS_TOKEN_REFRESH_MARGIN_SECONDS >
      nowSeconds
  ) {
    return cachedAccessToken.value;
  }

  const assertion = await createSignedJwt(account, nowSeconds);
  const response = await fetch(GOOGLE_TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: JWT_BEARER_GRANT_TYPE, assertion }),
    signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
  });
  if (!response.ok) {
    throw new Error(`Google token request failed: ${response.status}`);
  }
  const body = await response.json() as Record<string, unknown>;
  const accessToken = body["access_token"];
  const expiresIn = body["expires_in"];
  if (typeof accessToken !== "string" || typeof expiresIn !== "number") {
    throw new Error("Invalid Google token response");
  }
  cachedAccessToken = {
    value: accessToken,
    expiresAtSeconds: nowSeconds + expiresIn,
  };
  return accessToken;
}

// MARK: - Send

// 기기 하나에 보낼 FCM 메시지
export function buildFcmMessage(
  deviceToken: string,
  content: PushContent,
): Record<string, unknown> {
  return {
    message: {
      token: deviceToken,
      notification: { title: content.title, body: content.body },
      data: { payload: JSON.stringify(content.payload) },
      apns: { payload: { aps: { sound: "default" } } },
    },
  };
}

export async function sendPush(
  accessToken: string,
  projectId: string,
  deviceToken: string,
  content: PushContent,
): Promise<FcmSendResult> {
  try {
    const response = await fetch(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      {
        method: "POST",
        headers: {
          "Authorization": `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify(buildFcmMessage(deviceToken, content)),
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
      },
    );
    if (response.ok) {
      await response.body?.cancel();
      return "sent";
    }
    const body = await response.json().catch(() => null);
    return classifyFcmError(response.status, body);
  } catch (error) {
    console.error("[fcm] send failed", error);
    return "failed";
  }
}

// FCM 오류 응답 중 기기 토큰을 더 이상 쓸 수 없는 경우 구분
// - 만료·삭제된 토큰(UNREGISTERED)
// - 형식이 잘못된 토큰(INVALID_ARGUMENT 중 토큰 관련 메시지만, 메시지 형식 오류와 구분)
export function classifyFcmError(
  status: number,
  body: unknown,
): FcmSendResult {
  const error = (body as { error?: Record<string, unknown> } | null)?.error;
  const details = Array.isArray(error?.["details"]) ? error["details"] : [];
  const errorCodes = details
    .map((detail) => (detail as Record<string, unknown>)?.["errorCode"])
    .filter((code): code is string => typeof code === "string");
  const message = typeof error?.["message"] === "string"
    ? error["message"]
    : "";

  if (errorCodes.includes(UNREGISTERED_ERROR_CODE)) {
    return "invalidToken";
  }
  if (
    errorCodes.includes(INVALID_ARGUMENT_ERROR_CODE) &&
    message.toLowerCase().includes(INVALID_TOKEN_MESSAGE_KEYWORD)
  ) {
    return "invalidToken";
  }
  console.error(`[fcm] send rejected status=${status}`, message);
  return "failed";
}

// MARK: - Private

async function importPrivateKey(pem: string): Promise<CryptoKey> {
  const base64 = pem
    .replace(PEM_HEADER, "")
    .replace(PEM_FOOTER, "")
    .replace(/\s/g, "");
  return await crypto.subtle.importKey(
    "pkcs8",
    decodeBase64(base64),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
}
