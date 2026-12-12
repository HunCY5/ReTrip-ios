// FCM 푸시 메시지 구성, 서비스 계정 해석, JWT 서명, 오류 응답 구분

import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { stub } from "jsr:@std/testing@1/mock";
import { decodeBase64Url } from "jsr:@std/encoding@1/base64url";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";
import {
  buildFcmMessage,
  buildJwtClaims,
  classifyFcmError,
  createSignedJwt,
  parseServiceAccount,
  type ServiceAccount,
} from "../_shared/fcm.ts";

const NOW_SECONDS = 1_700_000_000;
const ACCOUNT: ServiceAccount = {
  projectId: "retrip-test",
  clientEmail: "push@retrip-test.iam.gserviceaccount.com",
  privateKey: "unused",
};

// 서명 검증용 RSA 키 (PEM 개인 키 + 공개 키)
async function generateServiceAccountKey() {
  const keyPair = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  );
  const pkcs8 = await crypto.subtle.exportKey("pkcs8", keyPair.privateKey);
  const lines = encodeBase64(new Uint8Array(pkcs8)).match(/.{1,64}/g) ?? [];
  const pem = [
    "-----BEGIN PRIVATE KEY-----",
    ...lines,
    "-----END PRIVATE KEY-----",
    "",
  ].join("\n");
  return { pem, publicKey: keyPair.publicKey };
}

function fcmErrorBody(message: string, errorCode?: string) {
  return {
    error: {
      message,
      details: errorCode
        ? [{
          "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError",
          errorCode,
        }]
        : [],
    },
  };
}

// 실패 응답 로그 출력 숨김
function silenceErrorLog() {
  return stub(console, "error", () => {});
}

Deno.test("서비스 계정: 프로젝트·계정 이메일·개인 키 읽기", () => {
  const account = parseServiceAccount(JSON.stringify({
    type: "service_account",
    project_id: "retrip-test",
    client_email: "push@retrip-test.iam.gserviceaccount.com",
    private_key:
      "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n",
  }));

  assertEquals(account.projectId, "retrip-test");
  assertEquals(account.clientEmail, "push@retrip-test.iam.gserviceaccount.com");
  assertEquals(
    account.privateKey,
    "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n",
  );
});

Deno.test("서비스 계정: 항목이 없거나 비어 있으면 실패", () => {
  assertThrows(() =>
    parseServiceAccount(JSON.stringify({
      project_id: "retrip-test",
      client_email: "push@retrip-test.iam.gserviceaccount.com",
    }))
  );
  assertThrows(() =>
    parseServiceAccount(JSON.stringify({
      project_id: "",
      client_email: "push@retrip-test.iam.gserviceaccount.com",
      private_key: "key",
    }))
  );
});

Deno.test("JWT 내용: FCM 권한으로 1시간 유효", () => {
  assertEquals(buildJwtClaims(ACCOUNT, NOW_SECONDS), {
    iss: ACCOUNT.clientEmail,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: NOW_SECONDS,
    exp: NOW_SECONDS + 3_600,
  });
});

Deno.test("JWT 서명: 서비스 계정 개인 키로 서명 (공개 키로 검증)", async () => {
  const { pem, publicKey } = await generateServiceAccountKey();
  const account = { ...ACCOUNT, privateKey: pem };

  const jwt = await createSignedJwt(account, NOW_SECONDS);
  const [header, claims, signature] = jwt.split(".");
  const decoder = new TextDecoder();

  assertEquals(JSON.parse(decoder.decode(decodeBase64Url(header))), {
    alg: "RS256",
    typ: "JWT",
  });
  assertEquals(
    JSON.parse(decoder.decode(decodeBase64Url(claims))),
    buildJwtClaims(account, NOW_SECONDS),
  );
  const isValid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    publicKey,
    decodeBase64Url(signature),
    new TextEncoder().encode(`${header}.${claims}`),
  );
  assertEquals(isValid, true);
});

Deno.test("푸시 메시지: payload를 JSON 문자열로 담고 알림음 포함", () => {
  const payload = {
    type: "COMPLETED",
    data: { albumId: 7, isRegeneration: false },
  };

  const message = buildFcmMessage("device-token", {
    title: "앨범 생성 완료!",
    body: "본문",
    payload,
  });

  assertEquals(message, {
    message: {
      token: "device-token",
      notification: { title: "앨범 생성 완료!", body: "본문" },
      data: { payload: JSON.stringify(payload) },
      apns: { payload: { aps: { sound: "default" } } },
    },
  });
});

Deno.test("FCM 오류: 등록 해제된 토큰 -> 기기 정리 대상", () => {
  assertEquals(
    classifyFcmError(
      404,
      fcmErrorBody("Requested entity was not found.", "UNREGISTERED"),
    ),
    "invalidToken",
  );
});

Deno.test("FCM 오류: 잘못된 기기 토큰 -> 기기 정리 대상", () => {
  assertEquals(
    classifyFcmError(
      400,
      fcmErrorBody(
        "The registration token is not a valid FCM registration token",
        "INVALID_ARGUMENT",
      ),
    ),
    "invalidToken",
  );
});

Deno.test("FCM 오류: 토큰과 무관한 잘못된 요청 -> 기기 유지", () => {
  using _ = silenceErrorLog();
  assertEquals(
    classifyFcmError(
      400,
      fcmErrorBody("Invalid JSON payload received.", "INVALID_ARGUMENT"),
    ),
    "failed",
  );
});

Deno.test("FCM 오류: 서버·알 수 없는 오류 -> 기기 유지", () => {
  using _ = silenceErrorLog();
  assertEquals(
    classifyFcmError(503, fcmErrorBody("Service unavailable.", "UNAVAILABLE")),
    "failed",
  );
  assertEquals(classifyFcmError(500, null), "failed");
  assertEquals(classifyFcmError(500, "not json"), "failed");
});
