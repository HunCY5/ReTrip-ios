// Suno(sunoapi.org) 음악 생성
// - 이미지 분석 결과(제목·스타일·가사)로 커스텀 모드 생성을 요청하고 작업 식별자(taskId)를 받음
// - 생성 결과는 콜백 URL로 전달됨 (콜백 URL에 검증 토큰 포함)

import { timingSafeEqual } from "jsr:@std/crypto@1/timing-safe-equal";
import { type Genre, hasLyrics, type VocalGender } from "./genre.ts";
import type { ImageAnalysis } from "./gemini.ts";

const SUNO_GENERATE_URL = "https://api.sunoapi.org/api/v1/generate";
const SUNO_CALLBACK_FUNCTION_PATH = "/functions/v1/suno-callback";
export const SUNO_CALLBACK_TOKEN_PARAM = "token";
const SUNO_SUCCESS_CODE = 200;
// 응답이 오지 않으면 실패로 처리해 음악 상태가 생성 중에 머물지 않게 함
const REQUEST_TIMEOUT_MS = 30_000;

// 콜백 종류 (text·first는 중간 단계, complete만 최종 결과)
const SunoCallbackType = {
  complete: "complete",
  error: "error",
} as const;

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
    signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
  });
  if (!response.ok) {
    throw new Error(`Suno request failed: ${response.status}`);
  }
  return parseSunoTaskId(await response.json());
}

// 완료 콜백 해석 결과
// - completed: 생성 완료 (첫 번째 곡 사용)
// - failed: 생성 실패 또는 결과 없음
// - ignored: 중간 단계 콜백이거나 작업 식별자가 없는 요청
export type SunoCallbackResult =
  | { kind: "completed"; taskId: string; audioUrl: string }
  | { kind: "failed"; taskId: string }
  | { kind: "ignored" };

export function parseSunoCallback(body: unknown): SunoCallbackResult {
  const callback = body as {
    code?: unknown;
    data?: { callbackType?: unknown; task_id?: unknown; data?: unknown };
  };
  const taskId = callback?.data?.task_id;
  if (typeof taskId !== "string" || !taskId) {
    return { kind: "ignored" };
  }

  const callbackType = callback.data?.callbackType;
  if (
    callback.code !== SUNO_SUCCESS_CODE ||
    callbackType === SunoCallbackType.error
  ) {
    return { kind: "failed", taskId };
  }
  if (callbackType !== SunoCallbackType.complete) {
    return { kind: "ignored" };
  }

  const tracks = callback.data?.data;
  const audioUrl = Array.isArray(tracks)
    ? (tracks[0] as { audio_url?: unknown })?.audio_url
    : undefined;
  if (typeof audioUrl !== "string" || !audioUrl) {
    return { kind: "failed", taskId };
  }
  return { kind: "completed", taskId, audioUrl };
}

// 콜백 URL의 검증 토큰 확인 (응답 시간으로 토큰을 추측하지 못하게 고정 시간 비교)
export function isValidCallbackToken(
  received: string | null,
  expected: string,
): boolean {
  if (!received) {
    return false;
  }
  const encoder = new TextEncoder();
  const receivedBytes = encoder.encode(received);
  const expectedBytes = encoder.encode(expected);
  return receivedBytes.length === expectedBytes.length &&
    timingSafeEqual(receivedBytes, expectedBytes);
}
