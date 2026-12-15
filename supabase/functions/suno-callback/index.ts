// Suno 완료 콜백 함수
// - Suno가 로그인 없이 호출하므로 콜백 URL의 검증 토큰으로 요청 확인
// - Suno는 15초 안에 응답을 요구하므로 상태 조회·실패 반영까지만 응답 전에 처리하고 파일 저장은 백그라운드에서 진행
// - 응답 전 DB 처리에 실패하면 오류로 응답해 Suno가 콜백을 다시 보내게 함
// - 완료: 생성된 음악을 music 버킷의 회원 폴더에 저장 -> 완료 상태·파일 경로 반영 -> 재생성이면 이전 파일 정리
// - 실패: 생성 중인 음악 상태를 실패로 반영
// - 같은 작업의 콜백이 여러 번 와도 한 번만 반영
// - 음악 파일은 작업마다 같은 이름으로 저장하므로 이 작업의 파일은 지우지 않고, 재생성 완료 시 이전 음악 파일만 정리
// - 완료·실패를 실제로 반영한 경우에만 알림 발송 (Suno 응답 제한 시간 때문에 실패 콜백의 알림은 응답 후 발송)

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { notifyMusicStatus } from "../_shared/alarm.ts";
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
import {
  completableMusicFilter,
  COMPLETED_STATUS,
  musicFileName,
} from "./completion.ts";

// Supabase Edge Runtime 제공: 응답 후에도 작업이 끝날 때까지 함수 실행 유지
declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const MUSIC_BUCKET = "music";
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
    const outcome = await failMusic(admin, result.taskId);
    if (!outcome.saved) {
      return retryLaterResponse();
    }
    if (outcome.failed) {
      EdgeRuntime.waitUntil(notifyFailure(admin, outcome.failed));
    }
    return jsonResponse(HttpStatus.ok, { received: true });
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
  let musicPath: string;
  try {
    musicPath = await saveMusicFile(admin, taskId, music.member_id, audioUrl);
  } catch (error) {
    console.error(`[suno-callback] failed albumId=${music.album_id}`, error);
    await failMusicAndNotify(admin, taskId);
    return;
  }

  // 아직 완료되지 않은 같은 작업만 갱신해 중복 콜백 중 하나만 반영
  // - Suno는 이미 응답을 받아 콜백을 다시 보내지 않으므로 일시적인 오류는 여기서 다시 시도
  const { data: updated, error } = await retryWhile(
    async () =>
      await admin
        .from("album_music")
        .update({ status: MusicStatus.completed, music_path: musicPath })
        .eq("task_id", taskId)
        .or(completableMusicFilter(musicPath))
        .select("album_id"),
    (result) => result.error !== null,
    COMPLETE_UPDATE_RETRY,
  );
  if (error) {
    console.error(`[suno-callback] failed albumId=${music.album_id}`, error);
    await failMusicAndNotify(admin, taskId);
    return;
  }
  // 다른 콜백이 먼저 반영했거나 재생성으로 작업이 바뀐 경우
  if (updated.length === 0) {
    return;
  }

  if (music.music_path && music.music_path !== musicPath) {
    await removeMusicFiles(admin, [music.music_path]);
  }
  console.log(`[suno-callback] completed albumId=${music.album_id}`);
  await notifyMusicStatus(
    admin,
    { albumId: music.album_id, memberId: music.member_id },
    "completed",
  );
}

// 생성된 음악을 회원 폴더에 작업 식별자 이름으로 저장하고 파일 경로 반환
async function saveMusicFile(
  admin: SupabaseClient,
  taskId: string,
  memberId: string,
  audioUrl: string,
): Promise<string> {
  const fileName = musicFileName(taskId);
  if (!fileName) {
    throw new Error("Invalid task id for music file name");
  }
  // 음악 파일 제공 호스트 확인용 로그
  console.log(`[suno-callback] audio host=${new URL(audioUrl).host}`);
  const bytes = await downloadFile(audioUrl, {
    timeoutMs: MUSIC_DOWNLOAD_TIMEOUT_MS,
    maxBytes: MAX_MUSIC_FILE_BYTES,
  });
  const path = memberFilePath(memberId, fileName);

  const { error } = await admin.storage.from(MUSIC_BUCKET).upload(
    path,
    bytes,
    { contentType: MUSIC_CONTENT_TYPE, upsert: true },
  );
  if (error) {
    throw error;
  }
  return path;
}

// MARK: - Fail

interface FailedMusicRow {
  album_id: number;
  member_id: string;
  music_path: string | null;
}

// saved: 실패 반영 처리 성공 여부, failed: 실제로 실패로 바뀐 행 (이미 처리된 작업이면 null)
interface FailOutcome {
  saved: boolean;
  failed: FailedMusicRow | null;
}

// 생성 중인 음악만 실패로 반영 (이미 완료된 음악은 유지)
async function failMusic(
  admin: SupabaseClient,
  taskId: string,
): Promise<FailOutcome> {
  const { data, error } = await admin
    .from("album_music")
    .update({ status: MusicStatus.failed })
    .eq("task_id", taskId)
    .eq("status", MusicStatus.creating)
    .select("album_id,member_id,music_path")
    .returns<FailedMusicRow[]>();
  if (error) {
    console.error("[suno-callback] failed to mark failure", error);
    return { saved: false, failed: null };
  }
  return { saved: true, failed: data[0] ?? null };
}

async function failMusicAndNotify(
  admin: SupabaseClient,
  taskId: string,
): Promise<void> {
  const { failed } = await failMusic(admin, taskId);
  if (failed) {
    await notifyFailure(admin, failed);
  }
}

// 이전 음악 파일이 있으면 재생성 실패, 없으면 처음 생성 실패 알림
async function notifyFailure(
  admin: SupabaseClient,
  music: FailedMusicRow,
): Promise<void> {
  await notifyMusicStatus(
    admin,
    { albumId: music.album_id, memberId: music.member_id },
    music.music_path ? "regenerationFailed" : "failed",
  );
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
