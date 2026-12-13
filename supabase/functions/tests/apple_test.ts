// Apple 토큰 해지: client secret 서명, 요청 본문, 토큰 응답 해석, 해지 요청 흐름

import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { stub } from "jsr:@std/testing@1/mock";
import {
  decodeBase64Url,
  encodeBase64Url,
} from "jsr:@std/encoding@1/base64url";
import { encodeBase64 } from "jsr:@std/encoding@1/base64";
import {
  AppleRevokeError,
  type AppleSignInConfig,
  buildClientSecretClaims,
  buildRevokeRequestBody,
  buildTokenRequestBody,
  createClientSecret,
  decodeIdTokenSubject,
  parseAllowedClientIds,
  parseTokenResponse,
  revokeAppleToken,
} from "../_shared/apple.ts";

const NOW_SECONDS = 1_700_000_000;
const CLIENT_ID = "com.swyp.VibeTrip";
const APPLE_SUBJECT = "001234.abcdef.1234";
const CONFIG: AppleSignInConfig = {
  teamId: "TEAM123456",
  keyId: "KEY1234567",
  privateKey: "unused",
  allowedClientIds: [CLIENT_ID],
};

// 서명 검증용 P-256 키 (PEM 개인 키 + 공개 키)
async function generateSignInKey() {
  const keyPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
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

// 서명 없는 id_token (Apple 응답 형식)
function idToken(payload: Record<string, unknown>): string {
  const encode = (value: unknown) =>
    encodeBase64Url(new TextEncoder().encode(JSON.stringify(value)));
  return `${encode({ alg: "RS256" })}.${encode(payload)}.signature`;
}

function decodeSegment(segment: string): Record<string, unknown> {
  return JSON.parse(new TextDecoder().decode(decodeBase64Url(segment)));
}

function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status });
}

// 실패 응답 로그 출력 숨김
function silenceErrorLog() {
  return stub(console, "error", () => {});
}

Deno.test("허용 번들 ID: 쉼표로 나누고 공백·빈 값 제외", () => {
  assertEquals(
    parseAllowedClientIds(" com.swyp.VibeTrip , ,com.swyp.VibeTrip.dev,"),
    ["com.swyp.VibeTrip", "com.swyp.VibeTrip.dev"],
  );
});

Deno.test("client secret 내용: 팀 ID 발급, 번들 ID 대상, 5분 유효", () => {
  assertEquals(buildClientSecretClaims(CONFIG, CLIENT_ID, NOW_SECONDS), {
    iss: "TEAM123456",
    iat: NOW_SECONDS,
    exp: NOW_SECONDS + 300,
    aud: "https://appleid.apple.com",
    sub: CLIENT_ID,
  });
});

Deno.test("client secret: ES256·키 ID 헤더와 Sign in with Apple 키 서명", async () => {
  const { pem, publicKey } = await generateSignInKey();
  const secret = await createClientSecret(
    { ...CONFIG, privateKey: pem },
    CLIENT_ID,
    NOW_SECONDS,
  );
  const [header, claims, signature] = secret.split(".");

  assertEquals(decodeSegment(header), { alg: "ES256", kid: "KEY1234567" });
  assertEquals(decodeSegment(claims)["sub"], CLIENT_ID);
  const verified = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    publicKey,
    decodeBase64Url(signature),
    new TextEncoder().encode(`${header}.${claims}`),
  );
  assertEquals(verified, true);
});

Deno.test("client secret: 줄바꿈이 \\n 문자로 저장된 키도 서명", async () => {
  const { pem, publicKey } = await generateSignInKey();
  const escapedPem = pem.replaceAll("\n", "\\n");
  const secret = await createClientSecret(
    { ...CONFIG, privateKey: escapedPem },
    CLIENT_ID,
    NOW_SECONDS,
  );
  const [header, claims, signature] = secret.split(".");

  const verified = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    publicKey,
    decodeBase64Url(signature),
    new TextEncoder().encode(`${header}.${claims}`),
  );
  assertEquals(verified, true);
});

Deno.test("요청 본문: 인증 코드 교환과 토큰 해지", () => {
  const tokenBody = buildTokenRequestBody(CLIENT_ID, "secret", "code-1");
  assertEquals(Object.fromEntries(tokenBody), {
    client_id: CLIENT_ID,
    client_secret: "secret",
    code: "code-1",
    grant_type: "authorization_code",
  });

  const revokeBody = buildRevokeRequestBody(CLIENT_ID, "secret", {
    token: "refresh-1",
    tokenTypeHint: "refresh_token",
    subject: APPLE_SUBJECT,
  });
  assertEquals(Object.fromEntries(revokeBody), {
    client_id: CLIENT_ID,
    client_secret: "secret",
    token: "refresh-1",
    token_type_hint: "refresh_token",
  });
});

Deno.test("토큰 응답: refresh token 우선, 없으면 access token", () => {
  const token = idToken({ sub: APPLE_SUBJECT });

  assertEquals(
    parseTokenResponse({
      refresh_token: "refresh-1",
      access_token: "access-1",
      id_token: token,
    }),
    {
      token: "refresh-1",
      tokenTypeHint: "refresh_token",
      subject: APPLE_SUBJECT,
    },
  );
  assertEquals(
    parseTokenResponse({ access_token: "access-1", id_token: token }),
    {
      token: "access-1",
      tokenTypeHint: "access_token",
      subject: APPLE_SUBJECT,
    },
  );
  assertEquals(parseTokenResponse({ id_token: token }), null);
  assertEquals(parseTokenResponse(null), null);
});

Deno.test("id_token 계정 식별자: 형식이 잘못되면 null", () => {
  assertEquals(
    decodeIdTokenSubject(idToken({ sub: APPLE_SUBJECT })),
    APPLE_SUBJECT,
  );
  assertEquals(decodeIdTokenSubject(idToken({})), null);
  assertEquals(decodeIdTokenSubject("not-a-jwt"), null);
  assertEquals(decodeIdTokenSubject("a.%%%.c"), null);
});

Deno.test("토큰 해지: 허용하지 않은 번들 ID는 Apple 요청 없이 거절", async () => {
  const fetchStub = stub(globalThis, "fetch", () => {
    throw new Error("fetch should not be called");
  });
  try {
    const error = await assertRejects(
      () =>
        revokeAppleToken(CONFIG, {
          clientId: "com.other.app",
          authorizationCode: "code-1",
          expectedSubject: APPLE_SUBJECT,
        }),
      AppleRevokeError,
    );
    assertEquals(error.kind, "invalidRequest");
    assertEquals(fetchStub.calls.length, 0);
  } finally {
    fetchStub.restore();
  }
});

Deno.test("토큰 해지: 코드 교환 후 받은 refresh token 해지", async () => {
  const { pem } = await generateSignInKey();
  const requests: { url: string; body: Record<string, string> }[] = [];
  const fetchStub = stub(
    globalThis,
    "fetch",
    (input: string | URL | Request, init?: RequestInit) => {
      const url = String(input);
      requests.push({
        url,
        body: Object.fromEntries(init?.body as URLSearchParams),
      });
      return Promise.resolve(
        url.endsWith("/auth/token")
          ? jsonResponse(200, {
            refresh_token: "refresh-1",
            id_token: idToken({ sub: APPLE_SUBJECT }),
          })
          : new Response(null, { status: 200 }),
      );
    },
  );
  try {
    await revokeAppleToken({ ...CONFIG, privateKey: pem }, {
      clientId: CLIENT_ID,
      authorizationCode: "code-1",
      expectedSubject: APPLE_SUBJECT,
    });

    assertEquals(requests.map((request) => request.url), [
      "https://appleid.apple.com/auth/token",
      "https://appleid.apple.com/auth/revoke",
    ]);
    assertEquals(requests[0].body["code"], "code-1");
    assertEquals(requests[1].body["token"], "refresh-1");
    assertEquals(requests[1].body["token_type_hint"], "refresh_token");
  } finally {
    fetchStub.restore();
  }
});

Deno.test("토큰 해지: 다른 Apple 계정의 토큰이면 해지하지 않고 거절", async () => {
  const { pem } = await generateSignInKey();
  const fetchStub = stub(
    globalThis,
    "fetch",
    () =>
      Promise.resolve(jsonResponse(200, {
        refresh_token: "refresh-1",
        id_token: idToken({ sub: "other.subject" }),
      })),
  );
  try {
    const error = await assertRejects(
      () =>
        revokeAppleToken({ ...CONFIG, privateKey: pem }, {
          clientId: CLIENT_ID,
          authorizationCode: "code-1",
          expectedSubject: APPLE_SUBJECT,
        }),
      AppleRevokeError,
    );
    assertEquals(error.kind, "invalidRequest");
    assertEquals(fetchStub.calls.length, 1);
  } finally {
    fetchStub.restore();
  }
});

Deno.test("토큰 해지: Apple 코드 교환·해지 실패는 Apple 응답 문제로 구분", async () => {
  const { pem } = await generateSignInKey();
  const config = { ...CONFIG, privateKey: pem };
  const request = {
    clientId: CLIENT_ID,
    authorizationCode: "code-1",
    expectedSubject: APPLE_SUBJECT,
  };
  const logStub = silenceErrorLog();

  const tokenFailure = stub(
    globalThis,
    "fetch",
    () => Promise.resolve(jsonResponse(400, { error: "invalid_grant" })),
  );
  try {
    const error = await assertRejects(
      () => revokeAppleToken(config, request),
      AppleRevokeError,
    );
    assertEquals(error.kind, "upstream");
  } finally {
    tokenFailure.restore();
  }

  const revokeFailure = stub(
    globalThis,
    "fetch",
    (input: string | URL | Request) =>
      Promise.resolve(
        String(input).endsWith("/auth/token")
          ? jsonResponse(200, {
            refresh_token: "refresh-1",
            id_token: idToken({ sub: APPLE_SUBJECT }),
          })
          : jsonResponse(503, {}),
      ),
  );
  try {
    const error = await assertRejects(
      () => revokeAppleToken(config, request),
      AppleRevokeError,
    );
    assertEquals(error.kind, "upstream");
  } finally {
    revokeFailure.restore();
    logStub.restore();
  }
});
