// AI 음악 신고 요청 검증과 디스코드 알림 (보내는 내용, 실패 처리)

import {
  assertEquals,
  assertRejects,
  assertStringIncludes,
} from "jsr:@std/assert@1";
import { stub } from "jsr:@std/testing@1/mock";
import { sendDiscordMessage } from "../_shared/discord.ts";
import {
  buildReportMessage,
  type MusicReport,
  notifyReport,
} from "../report-music/notification.ts";
import { parseReportMusicRequest } from "../report-music/request.ts";

const ALBUM_ID = 42;
const WEBHOOK_SECRET = "webhook-secret";
const WEBHOOK_URL = `https://discord.example/api/webhooks/1/${WEBHOOK_SECRET}`;
const REPORT: MusicReport = {
  id: 7,
  reason: "COPYRIGHT",
  reportedAt: new Date(1_700_000_000_500),
};

// MARK: - 요청 검증

Deno.test("앨범 id와 신고 사유가 올바름 -> 요청 값 반환", () => {
  for (const reason of ["INAPPROPRIATE_LYRICS", "COPYRIGHT", "ETC"] as const) {
    assertEquals(
      parseReportMusicRequest({ albumId: ALBUM_ID, reason }),
      { albumId: ALBUM_ID, reason },
    );
  }
});

Deno.test("앨범 id가 정수가 아니거나 0 이하 -> null", () => {
  for (const albumId of ["42", 1.5, 0, -1, undefined]) {
    assertEquals(parseReportMusicRequest({ albumId, reason: "ETC" }), null);
  }
});

Deno.test("모르는 신고 사유이거나 본문이 없음 -> null", () => {
  for (const reason of ["SPAM", "", 1, undefined]) {
    assertEquals(parseReportMusicRequest({ albumId: ALBUM_ID, reason }), null);
  }
  assertEquals(parseReportMusicRequest(null), null);
});

// MARK: - 디스코드 알림

Deno.test("알림에는 신고 번호·사유·시각만 포함", () => {
  assertEquals(
    buildReportMessage(REPORT),
    [
      "**새 AI 음악 신고**",
      "신고 번호: 7",
      "사유: 저작권 침해 의심",
      "시각: <t:1700000000:f>",
    ].join("\n"),
  );
});

Deno.test("웹훅으로 메시지 1건 전송, 멘션 비활성", async () => {
  const requests: { url: string; init?: RequestInit }[] = [];
  const fetchStub = stub(globalThis, "fetch", (input, init) => {
    requests.push({ url: String(input), init });
    return Promise.resolve(new Response(null, { status: 204 }));
  });
  try {
    await notifyReport(WEBHOOK_URL, REPORT);
  } finally {
    fetchStub.restore();
  }

  assertEquals(requests.length, 1);
  assertEquals(requests[0].url, WEBHOOK_URL);
  assertEquals(requests[0].init?.method, "POST");
  assertEquals(JSON.parse(String(requests[0].init?.body)), {
    content: buildReportMessage(REPORT),
    allowed_mentions: { parse: [] },
  });
});

Deno.test("웹훅 미등록 -> 전송하지 않고 종료", async () => {
  const fetchStub = stub(
    globalThis,
    "fetch",
    () => Promise.reject(new Error("호출되면 안 됨")),
  );
  const warnStub = stub(console, "warn", () => {});
  try {
    await notifyReport(undefined, REPORT);
    assertEquals(fetchStub.calls.length, 0);
    assertEquals(warnStub.calls.length, 1);
  } finally {
    fetchStub.restore();
    warnStub.restore();
  }
});

Deno.test("전송 실패 -> 예외 없이 로그만 남기고 웹훅 주소는 노출하지 않음", async () => {
  const failures = [
    () => Promise.reject(new TypeError(`error for url (${WEBHOOK_URL})`)),
    () => Promise.resolve(new Response("{}", { status: 500 })),
  ];
  for (const failure of failures) {
    const fetchStub = stub(globalThis, "fetch", failure);
    const errorStub = stub(console, "error", () => {});
    try {
      await notifyReport(WEBHOOK_URL, REPORT);

      assertEquals(errorStub.calls.length, 1);
      const logged = errorStub.calls[0].args.map((arg) =>
        arg instanceof Error ? `${arg.message}\n${arg.stack}` : String(arg)
      ).join("\n");
      assertStringIncludes(logged, "reportId=7");
      assertEquals(logged.includes(WEBHOOK_SECRET), false);
    } finally {
      fetchStub.restore();
      errorStub.restore();
    }
  }
});

Deno.test("디스코드가 오류로 응답 -> 상태 코드를 담아 throw", async () => {
  const fetchStub = stub(
    globalThis,
    "fetch",
    () => Promise.resolve(new Response("{}", { status: 429 })),
  );
  try {
    await assertRejects(
      () => sendDiscordMessage(WEBHOOK_URL, "내용"),
      Error,
      "429",
    );
  } finally {
    fetchStub.restore();
  }
});
