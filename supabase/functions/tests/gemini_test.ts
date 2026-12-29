// 커버 사진 분석 요청 구성과 응답 해석

import {
  assertEquals,
  assertStringIncludes,
  assertThrows,
} from "jsr:@std/assert@1";
import { buildGeminiRequest, parseImageAnalysis } from "../_shared/gemini.ts";
import { renderImageAnalysisPrompt } from "../_shared/imageAnalysisPrompt.ts";

const LYRICS = "[Verse 1] 바다 위로 [Chorus] 다시 떠나";
const MUSIC_STYLE = "K-Pop, Female vocal, 110 BPM, airy pads, breezy";

function geminiResponse(text: string): unknown {
  return { candidates: [{ content: { parts: [{ text }] } }] };
}

Deno.test("프롬프트에 여행지·장르·보컬·코멘트 반영", () => {
  const prompt = renderImageAnalysisPrompt({
    region: "제주",
    genre: "K_POP",
    vocalGender: "F",
    comment: "바람이 좋았던 여행",
    language: "ko",
  });

  assertStringIncludes(prompt, "- Travel Location: 제주");
  assertStringIncludes(prompt, "- Selected Genre: K_POP");
  assertStringIncludes(prompt, "- User-Selected Gender: Female");
  assertStringIncludes(prompt, "- Album Commentary: 바람이 좋았던 여행");
});

Deno.test("요청 본문: 커버 사진(base64)과 프롬프트를 함께 보내고 JSON 응답 요청", () => {
  const body = buildGeminiRequest("prompt", {
    bytes: new Uint8Array([1, 2, 3]),
    mimeType: "image/jpeg",
  }) as {
    contents: { parts: Record<string, unknown>[] }[];
    generationConfig: { responseMimeType: string };
  };

  const parts = body.contents[0].parts;
  assertEquals(parts[0], {
    inline_data: { mime_type: "image/jpeg", data: "AQID" },
  });
  assertEquals(parts[1], { text: "prompt" });
  assertEquals(body.generationConfig.responseMimeType, "application/json");
});

Deno.test("응답 JSON -> 제목·스타일·가사", () => {
  const analysis = parseImageAnalysis(
    geminiResponse(
      JSON.stringify({
        title: "제주 바람",
        musicStyle: MUSIC_STYLE,
        lyrics: LYRICS,
      }),
    ),
    "ko",
  );

  assertEquals(analysis, {
    title: "제주 바람",
    musicStyle: MUSIC_STYLE,
    lyrics: LYRICS,
  });
});

Deno.test("코드 블록으로 감싼 응답도 해석", () => {
  const json = JSON.stringify({
    title: "노을",
    musicStyle: MUSIC_STYLE,
    lyrics: LYRICS,
  });

  assertEquals(
    parseImageAnalysis(geminiResponse("```json\n" + json + "\n```"), "ko")
      .title,
    "노을",
  );
});

Deno.test("한국어 제목은 최대 길이(15자)에 맞춰 자름", () => {
  const longTitle = "가나다라마바사아자차카타파하가나다";

  const analysis = parseImageAnalysis(
    geminiResponse(
      JSON.stringify({
        title: longTitle,
        musicStyle: MUSIC_STYLE,
        lyrics: LYRICS,
      }),
    ),
    "ko",
  );

  assertEquals(analysis.title, "가나다라마바사아자차카타파하가");
});

Deno.test("빠진 항목이 있거나 응답 텍스트가 없으면 throw", () => {
  assertThrows(() =>
    parseImageAnalysis(
      geminiResponse(JSON.stringify({ title: "제목", musicStyle: "" })),
      "ko",
    )
  );
  assertThrows(() => parseImageAnalysis({ candidates: [] }, "ko"));
  assertThrows(() => parseImageAnalysis(geminiResponse("not json"), "ko"));
});

Deno.test("프롬프트: 언어별 제목과 가사 언어 요청", () => {
  const input = {
    region: "Jeju",
    genre: "BALLAD",
    vocalGender: "F",
    comment: "",
  } as const;

  const korean = renderImageAnalysisPrompt({ ...input, language: "ko" });
  assertStringIncludes(korean, "a poetic Korean title (under 15 chars)");
  assertStringIncludes(
    korean,
    "- Language: Pop(EN), J-Pop(JP), Latin(ES/EN), Classical/Ballad(KR), Others(KR/EN mix).",
  );

  const english = renderImageAnalysisPrompt({ ...input, language: "en" });
  assertStringIncludes(english, "a poetic English title (under 30 chars)");
  assertStringIncludes(
    english,
    "- Language: K-Pop(KR/EN mix), J-Pop(JP), Latin(ES/EN), Others(EN).",
  );
});

Deno.test("영어 제목은 최대 길이(30자)를 넘으면 단어 단위로 자름", () => {
  const parseTitle = (title: string) =>
    parseImageAnalysis(
      geminiResponse(
        JSON.stringify({ title, musicStyle: MUSIC_STYLE, lyrics: LYRICS }),
      ),
      "en",
    ).title;

  assertEquals(
    parseTitle("Summer Nights in Dotonbori"),
    "Summer Nights in Dotonbori",
  );
  assertEquals(
    parseTitle("Golden Sunset Over the Emerald Sea"),
    "Golden Sunset Over the Emerald",
  );
  assertEquals(
    parseTitle("Whispering Waves of the Emerald Coast"),
    "Whispering Waves of the",
  );
});
