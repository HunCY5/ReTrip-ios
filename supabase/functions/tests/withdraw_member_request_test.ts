// 회원 탈퇴 요청 본문 검증 (Apple 인증 코드·번들 ID)

import { assertEquals } from "jsr:@std/assert@1";
import { parseAppleRevokeRequest } from "../withdraw-member/request.ts";

Deno.test("탈퇴 요청: 인증 코드와 번들 ID를 앞뒤 공백 없이 읽기", () => {
  assertEquals(
    parseAppleRevokeRequest({
      authorizationCode: " code-1 ",
      clientId: " com.swyp.VibeTrip ",
    }),
    { authorizationCode: "code-1", clientId: "com.swyp.VibeTrip" },
  );
});

Deno.test("탈퇴 요청: 인증 코드나 번들 ID가 없거나 비어 있으면 null", () => {
  assertEquals(parseAppleRevokeRequest(null), null);
  assertEquals(parseAppleRevokeRequest({}), null);
  assertEquals(
    parseAppleRevokeRequest({ authorizationCode: "code-1" }),
    null,
  );
  assertEquals(
    parseAppleRevokeRequest({
      authorizationCode: "  ",
      clientId: "com.swyp.VibeTrip",
    }),
    null,
  );
  assertEquals(
    parseAppleRevokeRequest({ authorizationCode: 1, clientId: "app" }),
    null,
  );
});
