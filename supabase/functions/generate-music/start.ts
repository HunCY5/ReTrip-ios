// 음악 생성 시작
// - 횟수 확인, 차감, 음악 상태 저장은 DB 함수(start_music_generation)에서 한 번에 처리
// - 시작하지 못한 요청은 이미지 분석과 음악 생성을 요청하기 전에 거절해 비용이 들지 않게 함

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { type Genre, hasLyrics, type VocalGender } from "../_shared/genre.ts";
import { errorResponse, HttpStatus } from "../_shared/http.ts";

// created: 처음 생성 시작, regenerated: 재생성 시작 (이전 음악 파일은 완료 시 정리하도록 유지)
// conflict: 이미 생성 중, limited: 하루 생성 횟수를 모두 사용
const START_RESULTS = [
  "created",
  "regenerated",
  "conflict",
  "limited",
] as const;

export type StartResult = typeof START_RESULTS[number] | "error";

export async function startMusicCreation(
  admin: Pick<SupabaseClient, "rpc">,
  target: { albumId: number; memberId: string },
  genre: Genre,
  vocalGender: VocalGender,
): Promise<StartResult> {
  const { data, error } = await admin.rpc("start_music_generation", {
    p_album_id: target.albumId,
    p_member_id: target.memberId,
    p_genre: genre,
    p_with_lyrics: hasLyrics(genre),
    p_vocal_gender: vocalGender,
  });
  if (error) {
    console.error("[generate-music] music start failed", error);
    return "error";
  }
  const result = START_RESULTS.find((value) => value === data);
  if (!result) {
    console.error("[generate-music] unknown start result", data);
    return "error";
  }
  return result;
}

// 생성을 시작하지 못한 경우의 응답, 시작했으면 null
export function startRejection(result: StartResult): Response | null {
  switch (result) {
    case "created":
    case "regenerated":
      return null;
    case "conflict":
      return errorResponse(
        HttpStatus.conflict,
        "Music is already being created",
      );
    case "limited":
      return errorResponse(HttpStatus.tooManyRequests, "Daily limit reached");
    case "error":
      return errorResponse(
        HttpStatus.internalServerError,
        "Failed to start music generation",
      );
  }
}
