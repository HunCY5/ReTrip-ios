// Gemini 커버 사진 분석
// - 커버 사진과 분석 프롬프트를 함께 보내 앨범 제목, 음악 스타일, 가사를 JSON으로 받음
// - 모델은 환경변수로 지정해 재배포 없이 교체 가능

import { encodeBase64 } from "jsr:@std/encoding@1/base64";
import {
  type ImageAnalysisInput,
  renderImageAnalysisPrompt,
} from "./imageAnalysisPrompt.ts";
import { type Language, MAX_TITLE_LENGTHS } from "./language.ts";

const GEMINI_API_BASE_URL =
  "https://generativelanguage.googleapis.com/v1beta/models";
const JSON_MIME_TYPE = "application/json";
// 응답이 오지 않으면 실패로 처리해 음악 상태가 생성 중에 머물지 않게 함
const REQUEST_TIMEOUT_MS = 60_000;

export interface ImageAnalysis {
  title: string;
  musicStyle: string;
  lyrics: string;
}

export interface CoverImage {
  bytes: Uint8Array;
  mimeType: string;
}

export interface GeminiConfig {
  apiKey: string;
  model: string;
}

// 커버 사진 분석 요청 본문
export function buildGeminiRequest(
  prompt: string,
  image: CoverImage,
): Record<string, unknown> {
  return {
    contents: [{
      role: "user",
      parts: [
        {
          inline_data: {
            mime_type: image.mimeType,
            data: encodeBase64(image.bytes),
          },
        },
        { text: prompt },
      ],
    }],
    generationConfig: { responseMimeType: JSON_MIME_TYPE },
  };
}

// 응답 본문 -> 분석 결과
// - 응답 텍스트가 코드 블록으로 감싸져 와도 JSON만 꺼내서 해석
// - 제목은 언어별 최대 길이에 맞춰 자름
export function parseImageAnalysis(
  response: unknown,
  language: Language,
): ImageAnalysis {
  const text = extractText(response);
  const parsed = JSON.parse(stripCodeFence(text)) as Record<string, unknown>;

  const title = requireText(parsed.title, "title");
  const musicStyle = requireText(parsed.musicStyle, "musicStyle");
  const lyrics = requireText(parsed.lyrics, "lyrics");

  return {
    title: limitTitle(title, language),
    musicStyle,
    lyrics,
  };
}

// 커버 사진 분석 요청 (실패 시 throw)
export async function analyzeCoverImage(
  config: GeminiConfig,
  image: CoverImage,
  input: ImageAnalysisInput,
): Promise<ImageAnalysis> {
  const response = await fetch(
    `${GEMINI_API_BASE_URL}/${config.model}:generateContent`,
    {
      method: "POST",
      headers: {
        "Content-Type": JSON_MIME_TYPE,
        "x-goog-api-key": config.apiKey,
      },
      body: JSON.stringify(
        buildGeminiRequest(renderImageAnalysisPrompt(input), image),
      ),
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    },
  );
  if (!response.ok) {
    throw new Error(`Gemini request failed: ${response.status}`);
  }
  return parseImageAnalysis(await response.json(), input.language);
}

// MARK: - Private

// 영어 제목은 단어 중간에서 끊기지 않게 마지막 단어 앞에서 자름
function limitTitle(title: string, language: Language): string {
  const characters = Array.from(title);
  const maxLength = MAX_TITLE_LENGTHS[language];
  if (characters.length <= maxLength) {
    return title;
  }
  const limited = characters.slice(0, maxLength).join("");
  const lastSpace = limited.lastIndexOf(" ");
  const endsAtWord = characters[maxLength] === " ";
  return language === "en" && !endsAtWord && lastSpace > 0
    ? limited.slice(0, lastSpace)
    : limited.trimEnd();
}

function extractText(response: unknown): string {
  const candidates = (response as { candidates?: unknown })?.candidates;
  const parts = Array.isArray(candidates)
    ? (candidates[0] as { content?: { parts?: unknown } })?.content?.parts
    : undefined;
  const text = Array.isArray(parts)
    ? parts
      .map((part) => (part as { text?: unknown }).text)
      .filter((value): value is string => typeof value === "string")
      .join("")
    : "";
  if (!text) {
    throw new Error("Gemini response has no text");
  }
  return text;
}

function stripCodeFence(text: string): string {
  const fenced = text.match(/```(?:json)?\s*([\s\S]*?)```/);
  return (fenced ? fenced[1] : text).trim();
}

function requireText(value: unknown, field: string): string {
  if (typeof value !== "string" || value.trim() === "") {
    throw new Error(`Gemini analysis is missing ${field}`);
  }
  return value.trim();
}
