// Suno(sunoapi.org) 음악 생성
// - 이미지 분석 결과(제목·스타일·가사)로 커스텀 모드 생성을 요청하고 작업 식별자(taskId)를 받음
// - 생성 결과는 콜백 URL로 전달됨 (콜백 URL에 검증 토큰 포함)

import { type Genre, hasLyrics, type VocalGender } from "./genre.ts";
import type { ImageAnalysis } from "./gemini.ts";

const SUNO_GENERATE_URL = "https://api.sunoapi.org/api/v1/generate";
const SUNO_CALLBACK_FUNCTION_PATH = "/functions/v1/suno-callback";
export const SUNO_CALLBACK_TOKEN_PARAM = "token";
const SUNO_SUCCESS_CODE = 200;

// 생성 가중치 (기존 서버와 같은 값)
const STYLE_WEIGHT = 0.65;
const WEIRDNESS_CONSTRAINT = 0.65;
const AUDIO_WEIGHT = 0.65;

// Suno 보컬 성별 표기 (보컬 없음은 생략)
const SUNO_VOCAL_GENDERS: Partial<Record<VocalGender, string>> = {
  M: "m",
  F: "f",
};

export interface SunoConfig {
  apiKey: string;
  model: string;
}

export interface SunoGenerateParams {
  model: string;
  callBackUrl: string;
  genre: Genre;
  vocalGender: VocalGender;
  analysis: ImageAnalysis;
}

// 커스텀 모드 생성 요청 본문 (연주곡 장르는 가사 없이 생성)
export function buildSunoGenerateRequest(
  params: SunoGenerateParams,
): Record<string, unknown> {
  const vocalGender = SUNO_VOCAL_GENDERS[params.vocalGender];
  return {
    customMode: true,
    instrumental: !hasLyrics(params.genre),
    model: params.model,
    callBackUrl: params.callBackUrl,
    prompt: params.analysis.lyrics,
    style: params.analysis.musicStyle,
    title: params.analysis.title,
    ...(vocalGender ? { vocalGender } : {}),
    styleWeight: STYLE_WEIGHT,
    weirdnessConstraint: WEIRDNESS_CONSTRAINT,
    audioWeight: AUDIO_WEIGHT,
  };
}

// 완료 콜백을 받을 함수 URL (검증 토큰을 쿼리로 전달)
export function buildSunoCallbackUrl(
  supabaseUrl: string,
  callbackToken: string,
): string {
  const url = new URL(SUNO_CALLBACK_FUNCTION_PATH, supabaseUrl);
  url.searchParams.set(SUNO_CALLBACK_TOKEN_PARAM, callbackToken);
  return url.toString();
}

// 생성 요청 응답 -> 작업 식별자 (요청이 거절되면 throw)
export function parseSunoTaskId(response: unknown): string {
  const body = response as { code?: unknown; data?: { taskId?: unknown } };
  const taskId = body?.data?.taskId;
  if (
    body?.code !== SUNO_SUCCESS_CODE || typeof taskId !== "string" || !taskId
  ) {
    throw new Error(`Suno generate rejected: ${JSON.stringify(response)}`);
  }
  return taskId;
}

// 음악 생성 요청 후 작업 식별자 반환
export async function requestMusicGeneration(
  apiKey: string,
  params: SunoGenerateParams,
): Promise<string> {
  const response = await fetch(SUNO_GENERATE_URL, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${apiKey}`,
    },
    body: JSON.stringify(buildSunoGenerateRequest(params)),
  });
  if (!response.ok) {
    throw new Error(`Suno request failed: ${response.status}`);
  }
  return parseSunoTaskId(await response.json());
}
