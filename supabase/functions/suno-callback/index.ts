// Suno 완료 콜백 함수
// - Suno가 로그인 없이 호출하므로 콜백 URL의 검증 토큰으로 요청 확인
// - Suno는 15초 안에 응답을 요구하므로 상태 조회·실패 반영까지만 응답 전에 처리하고 파일 저장은 백그라운드에서 진행
// - 응답 전 DB 처리에 실패하면 오류로 응답해 Suno가 콜백을 다시 보내게 함
// - 완료: 생성된 음악을 music 버킷의 회원 폴더에 저장 -> 완료 상태·파일 경로 반영 -> 재생성이면 이전 파일 정리
// - 실패: 생성 중인 음악 상태를 실패로 반영
// - 같은 작업의 콜백이 여러 번 와도 한 번만 반영

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { downloadFile } from "../_shared/download.ts";
import { errorResponse, HttpStatus, jsonResponse } from "../_shared/http.ts";
import {
  isValidCallbackToken,
  parseSunoCallback,
  SUNO_CALLBACK_TOKEN_PARAM,
} from "../_shared/suno.ts";
import { memberFilePath } from "../_shared/storagePath.ts";
import { retryWhile } from "../_shared/retry.ts";
import { createAdminClient, requireEnv } from "../_shared/supabase.ts";
import { completableMusicFilter, COMPLETED_STATUS } from "./completion.ts";

// Supabase Edge Runtime 제공: 응답 후에도 작업이 끝날 때까지 함수 실행 유지
declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const MUSIC_BUCKET = "music";
const MUSIC_FILE_EXTENSION = "mp3";
const MUSIC_CONTENT_TYPE = "audio/mpeg";
const MUSIC_DOWNLOAD_TIMEOUT_MS = 60_000;
// music 버킷 업로드 한도(30MB)와 같은 값
const MAX_MUSIC_FILE_BYTES = 30 * 1024 * 1024;
// 완료 반영이 일시적으로 실패했을 때 다시 시도하는 횟수와 간격
const COMPLETE_UPDATE_RETRY = { attempts: 3, delayMs: 1_000 };

const MusicStatus = {
  creating: "CREATING",
  completed: COMPLETED_STATUS,
  failed: "FAILED",
} as const;

interface AlbumMusicRow {
  album_id: number;
  member_id: string;
  status: string;
  music_path: string | null;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return errorResponse(HttpStatus.methodNotAllowed, "Method not allowed");
  }

  const token = new URL(req.url).searchParams.get(SUNO_CALLBACK_TOKEN_PARAM);
  if (!isValidCallbackToken(token, requireEnv("SUNO_CALLBACK_TOKEN"))) {
    return errorResponse(HttpStatus.unauthorized, "Invalid callback token");
  }

  const result = parseSunoCallback(await readJson(req));
  if (result.kind === "ignored") {
    return jsonResponse(HttpStatus.ok, { received: true });
  }

  const admin = createAdminClient();
  if (result.kind === "failed") {
    return await failMusic(admin, result.taskId)
      ? jsonResponse(HttpStatus.ok, { received: true })
      : retryLaterResponse();
  }

  const lookup = await findMusic(admin, result.taskId);
  if (lookup.kind === "error") {
    return retryLaterResponse();
  }
  // 모르는 작업(재생성으로 교체된 이전 요청 등)이거나 이미 반영된 작업은 무시
  if (
    lookup.kind === "found" && lookup.music.status !== MusicStatus.completed
  ) {
    EdgeRuntime.waitUntil(
      completeMusic(admin, result.taskId, result.audioUrl, lookup.music),
    );
  }
  return jsonResponse(HttpStatus.ok, { received: true });
});

// MARK: - Complete

async function completeMusic(
  admin: SupabaseClient,
  taskId: string,
  audioUrl: string,
  music: AlbumMusicRow,
): Promise<void> {
  let uploadedPath: string;
  try {
    uploadedPath = await saveMusicFile(admin, music.member_id, audioUrl);
  } catch (error) {
    console.error(`[suno-callback] failed albumId=${music.album_id}`, error);
    await failMusic(admin, taskId);
    return;
  }

  // 아직 완료되지 않은 같은 작업만 갱신해 중복 콜백 중 하나만 반영
  // - Suno는 이미 응답을 받아 콜백을 다시 보내지 않으므로 일시적인 오류는 여기서 다시 시도
  let attemptCount = 0;
  const { data: updated, error } = await retryWhile(
    async () => {
      attemptCount++;
      return await admin
        .from("album_music")
        .update({ status: MusicStatus.completed, music_path: uploadedPath })
        .eq("task_id", taskId)
        .or(completableMusicFilter(uploadedPath))
        .select("album_id");
    },
    (result) => result.error !== null,
    COMPLETE_UPDATE_RETRY,
  );
  if (error) {
    // 완료가 이미 반영됐을 수도 있으므로 저장한 파일은 지우지 않음
    console.error(`[suno-callback] failed albumId=${music.album_id}`, error);
    await failMusic(admin, taskId);
    return;
  }
  if (updated.length === 0) {
    // 다시 시도한 끝에 0건이면 앞선 시도가 반영된 뒤 재생성으로 작업이 바뀌었을 수 있으므로 파일 유지
    // (재생성이 완료되면 이전 음악 파일로 정리됨)
    if (attemptCount === 1) {
      await removeMusicFiles(admin, [uploadedPath]);
    }
    return;
  }

  if (music.music_path && music.music_path !== uploadedPath) {
    await removeMusicFiles(admin, [music.music_path]);
  }
  console.log(`[suno-callback] completed albumId=${music.album_id}`);
}

// 생성된 음악을 회원 폴더에 저장하고 파일 경로 반환
async function saveMusicFile(
  admin: SupabaseClient,
  memberId: string,
  audioUrl: string,
): Promise<string> {
  // 음악 파일 제공 호스트 확인용 로그
  console.log(`[suno-callback] audio host=${new URL(audioUrl).host}`);
  const bytes = await downloadFile(audioUrl, {
    timeoutMs: MUSIC_DOWNLOAD_TIMEOUT_MS,
    maxBytes: MAX_MUSIC_FILE_BYTES,
  });
  const path = memberFilePath(
    memberId,
    `${crypto.randomUUID()}.${MUSIC_FILE_EXTENSION}`,
  );

  const { error } = await admin.storage.from(MUSIC_BUCKET).upload(
    path,
    bytes,
    { contentType: MUSIC_CONTENT_TYPE },
  );
  if (error) {
    throw error;
  }
  return path;
}

// MARK: - Fail

// 생성 중인 음악만 실패로 반영 (이미 완료된 음악은 유지)
async function failMusic(
  admin: SupabaseClient,
  taskId: string,
): Promise<boolean> {
  const { error } = await admin
    .from("album_music")
    .update({ status: MusicStatus.failed })
    .eq("task_id", taskId)
    .eq("status", MusicStatus.creating);
  if (error) {
    console.error("[suno-callback] failed to mark failure", error);
    return false;
  }
  return true;
}

// MARK: - Helpers

type MusicLookup =
  | { kind: "found"; music: AlbumMusicRow }
  | { kind: "notFound" }
  | { kind: "error" };

async function findMusic(
  admin: SupabaseClient,
  taskId: string,
): Promise<MusicLookup> {
  const { data, error } = await admin
    .from("album_music")
    .select("album_id,member_id,status,music_path")
    .eq("task_id", taskId)
    .maybeSingle<AlbumMusicRow>();
  if (error) {
    console.error("[suno-callback] music lookup failed", error);
    return { kind: "error" };
  }
  return data ? { kind: "found", music: data } : { kind: "notFound" };
}

// 처리하지 못한 콜백: 오류로 응답해 Suno가 다시 보내게 함
function retryLaterResponse(): Response {
  return errorResponse(
    HttpStatus.internalServerError,
    "Callback processing failed",
  );
}

// 파일 삭제 (실패해도 상태 반영에는 영향 없음)
async function removeMusicFiles(
  admin: SupabaseClient,
  paths: string[],
): Promise<void> {
  const { error } = await admin.storage.from(MUSIC_BUCKET).remove(paths);
  if (error) {
    console.error("[suno-callback] file cleanup failed", error);
  }
}

async function readJson(req: Request): Promise<unknown> {
  try {
    return await req.json();
  } catch {
    return null;
  }
}
