// 문의 요청 검증과 디스코드 알림 (보내는 내용, 실패 처리)

import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { stub } from "jsr:@std/testing@1/mock";
import {
  buildInquiryMessage,
  type Inquiry,
  notifyInquiry,
} from "../send-inquiry/notification.ts";
import { parseInquiryRequest } from "../send-inquiry/request.ts";

const VALID_BODY = {
  category: "BUG",
  replyEmail: "traveler@example.com",
  content: "사진을 고르면 화면이 멈춰요.",
  appVersion: "1.0.10",
  osVersion: "26.5.0",
  deviceModel: "iPhone18,1",
};
const MAX_CONTENT_LENGTH = 1_000;
const WEBHOOK_SECRET = "webhook-secret";
const WEBHOOK_URL = `https://discord.example/api/webhooks/1/${WEBHOOK_SECRET}`;
const INQUIRY: Inquiry = {
  id: 7,
  category: "SUGGESTION",
  appVersion: "1.0.10",
  receivedAt: new Date(1_700_000_000_500),
};

// MARK: - 요청 검증

Deno.test("문의: 올바른 요청 -> 유형별 요청 값 반환", () => {
  for (const category of ["BUG", "SUGGESTION", "ETC"] as const) {
    assertEquals(
      parseInquiryRequest({ ...VALID_BODY, category }),
      { ...VALID_BODY, category },
    );
  }
});

Deno.test("문의: 이메일과 내용의 앞뒤 공백 제거", () => {
  const request = parseInquiryRequest({
    ...VALID_BODY,
    replyEmail: " traveler@example.com ",
    content: "\n 첫 줄\n둘째 줄 \n",
  });
  assertEquals(request?.replyEmail, "traveler@example.com");
  assertEquals(request?.content, "첫 줄\n둘째 줄");
});

Deno.test("문의: 모르는 유형·잘못된 이메일·빈 내용 -> null", () => {
  const invalidFields = [
    { category: "SPAM" },
    { category: undefined },
    { replyEmail: "" },
    { replyEmail: "traveler" },
    { replyEmail: "traveler@example" },
    { replyEmail: "a b@example.com" },
    { replyEmail: `${"a".repeat(250)}@example.com` },
    { content: "" },
    { content: " \n " },
    { content: 1 },
  ];
  for (const fields of invalidFields) {
    assertEquals(
      parseInquiryRequest({ ...VALID_BODY, ...fields }),
      null,
      JSON.stringify(fields),
    );
  }
  assertEquals(parseInquiryRequest(null), null);
});

Deno.test("문의: 내용은 DB와 같은 기준으로 1,000자까지 허용", () => {
  for (const character of ["가", "🎵"]) {
    const longest = character.repeat(MAX_CONTENT_LENGTH);
    assertEquals(
      parseInquiryRequest({ ...VALID_BODY, content: longest })?.content,
      longest,
    );
    assertEquals(
      parseInquiryRequest({ ...VALID_BODY, content: longest + character }),
      null,
    );
  }
});

Deno.test("문의: 앱·기기 정보가 없거나 형식이 다름 -> null", () => {
  for (const key of ["appVersion", "osVersion", "deviceModel"]) {
    for (const value of [undefined, "", "**1.0**", "1".repeat(51)]) {
      assertEquals(parseInquiryRequest({ ...VALID_BODY, [key]: value }), null);
    }
  }
});

// MARK: - 디스코드 알림

Deno.test("문의: 알림에는 문의 번호·유형·앱 버전·시각만 포함", () => {
  assertEquals(
    buildInquiryMessage(INQUIRY),
    [
      "**새 문의**",
      "문의 번호: 7",
      "유형: 기능 제안",
      "앱 버전: 1.0.10",
      "시각: <t:1700000000:f>",
    ].join("\n"),
  );
});

Deno.test("문의: 웹훅 미등록 -> 전송하지 않고 종료", async () => {
  const fetchStub = stub(
    globalThis,
    "fetch",
    () => Promise.reject(new Error("호출되면 안 됨")),
  );
  const warnStub = stub(console, "warn", () => {});
  try {
    await notifyInquiry(undefined, INQUIRY);
    assertEquals(fetchStub.calls.length, 0);
    assertEquals(warnStub.calls.length, 1);
  } finally {
    fetchStub.restore();
    warnStub.restore();
  }
});

Deno.test("문의: 전송 실패 -> 예외 없이 로그만 남기고 웹훅 주소는 노출하지 않음", async () => {
  const fetchStub = stub(
    globalThis,
    "fetch",
    () => Promise.reject(new TypeError(`error for url (${WEBHOOK_URL})`)),
  );
  const errorStub = stub(console, "error", () => {});
  try {
    await notifyInquiry(WEBHOOK_URL, INQUIRY);

    const logged = errorStub.calls.flatMap((call) => call.args).map(String)
      .join("\n");
    assertStringIncludes(logged, "inquiryId=7");
    assertEquals(logged.includes(WEBHOOK_SECRET), false);
  } finally {
    fetchStub.restore();
    errorStub.restore();
  }
});
