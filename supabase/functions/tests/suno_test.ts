// Suno 생성 요청 구성, 작업 식별자 해석, 완료 콜백 해석, 검증 토큰 확인

import { assertEquals, assertFalse, assertThrows } from "jsr:@std/assert@1";
import {
  buildSunoCallbackUrl,
  buildSunoGenerateRequest,
  isValidCallbackToken,
  parseSunoCallback,
  parseSunoTaskId,
} from "../_shared/suno.ts";

const TASK_ID = "5c79c3d2-task";
const AUDIO_URL = "https://cdn.example.com/track.mp3";
const CALLBACK_URL = "https://test.supabase.co/functions/v1/suno-callback";
const ANALYSIS = {
  title: "제주 바람",
  musicStyle: "K-Pop, Female vocal, 110 BPM",
  lyrics: "[Verse 1] 바다 위로",
};

// MARK: - 생성 요청

Deno.test("가사 포함 장르: 가사와 보컬 성별을 포함한 커스텀 모드 요청", () => {
  assertEquals(
    buildSunoGenerateRequest({
      model: "V6",
      callBackUrl: CALLBACK_URL,
      genre: "K_POP",
      vocalGender: "F",
      analysis: ANALYSIS,
    }),
    {
      customMode: true,
      instrumental: false,
      model: "V6",
      callBackUrl: CALLBACK_URL,
      prompt: ANALYSIS.lyrics,
      style: ANALYSIS.musicStyle,
      title: ANALYSIS.title,
      vocalGender: "f",
      styleWeight: 0.65,
      weirdnessConstraint: 0.65,
      audioWeight: 0.65,
    },
  );
});

Deno.test("연주곡 장르: 연주곡으로 요청하고 보컬 성별은 생략", () => {
  const body = buildSunoGenerateRequest({
    model: "V6",
    callBackUrl: CALLBACK_URL,
    genre: "LO_FI",
    vocalGender: "N",
    analysis: ANALYSIS,
  });

  assertEquals(body.instrumental, true);
  assertFalse("vocalGender" in body);
});

Deno.test("콜백 URL: 함수 경로에 검증 토큰을 쿼리로 추가", () => {
  assertEquals(
    buildSunoCallbackUrl("https://test.supabase.co", "a b/c"),
    `${CALLBACK_URL}?token=a+b%2Fc`,
  );
});

Deno.test("생성 요청 응답 -> 작업 식별자", () => {
  assertEquals(
    parseSunoTaskId({ code: 200, msg: "success", data: { taskId: TASK_ID } }),
    TASK_ID,
  );
});

Deno.test("생성 요청이 거절되거나 작업 식별자가 없으면 throw", () => {
  assertThrows(() =>
    parseSunoTaskId({ code: 429, msg: "insufficient credits", data: null })
  );
  assertThrows(() => parseSunoTaskId({ code: 200, data: {} }));
});

// MARK: - 완료 콜백

function callback(
  code: number,
  callbackType: string,
  tracks: unknown,
): unknown {
  return {
    code,
    msg: "",
    data: { callbackType, task_id: TASK_ID, data: tracks },
  };
}

Deno.test("complete 콜백 -> 첫 번째 곡으로 완료", () => {
  assertEquals(
    parseSunoCallback(
      callback(200, "complete", [
        { id: "1", audio_url: AUDIO_URL },
        { id: "2", audio_url: "https://cdn.example.com/second.mp3" },
      ]),
    ),
    { kind: "completed", taskId: TASK_ID, audioUrl: AUDIO_URL },
  );
});

Deno.test("error 콜백이나 실패 코드 -> 실패", () => {
  assertEquals(parseSunoCallback(callback(400, "error", null)), {
    kind: "failed",
    taskId: TASK_ID,
  });
  assertEquals(parseSunoCallback(callback(500, "complete", [])), {
    kind: "failed",
    taskId: TASK_ID,
  });
});

Deno.test("complete인데 곡이 없으면 실패", () => {
  assertEquals(parseSunoCallback(callback(200, "complete", [])), {
    kind: "failed",
    taskId: TASK_ID,
  });
});

Deno.test("중간 단계(text·first) 콜백이나 작업 식별자 없는 요청 -> 무시", () => {
  assertEquals(parseSunoCallback(callback(200, "text", [])), {
    kind: "ignored",
  });
  assertEquals(
    parseSunoCallback(callback(200, "first", [{ audio_url: AUDIO_URL }])),
    { kind: "ignored" },
  );
  assertEquals(parseSunoCallback({ code: 200, data: {} }), {
    kind: "ignored",
  });
  assertEquals(parseSunoCallback(null), { kind: "ignored" });
});

// MARK: - 검증 토큰

Deno.test("검증 토큰: 같을 때만 통과", () => {
  assertEquals(isValidCallbackToken("secret-token", "secret-token"), true);
  assertEquals(isValidCallbackToken("secret-tokem", "secret-token"), false);
  assertEquals(isValidCallbackToken("short", "secret-token"), false);
  assertEquals(isValidCallbackToken(null, "secret-token"), false);
});
