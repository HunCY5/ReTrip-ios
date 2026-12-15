// 앨범 음악 생성 함수
// - 로그인한 회원의 앨범인지 확인 후 음악 상태를 생성 중으로 저장하고 바로 응답
// - 이후 백그라운드에서 커버 사진 분석(Gemini) -> Suno 생성 요청 -> 작업 식별자·가사·제목 저장
// - 생성 중인 앨범에 다시 요청하면 거절해 Suno 요청이 중복되지 않게 함
// - 백그라운드 처리 중 실패하면 음악 상태를 실패로 반영
// - 처음 생성이면 생성 중 알림, 백그라운드 처리 실패 시 실패 알림 발송 (재생성 시작은 알림 없음)

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { notifyMusicStatus } from "../_shared/alarm.ts";
import { analyzeCoverImage, type CoverImage } from "../_shared/gemini.ts";
import { type Genre, hasLyrics, type VocalGender } from "../_shared/genre.ts";
import { errorResponse, HttpStatus, jsonResponse } from "../_shared/http.ts";
import {
  buildSunoCallbackUrl,
  requestMusicGeneration,
} from "../_shared/suno.ts";
import {
  createAdminClient,
  createUserClient,
  requireEnv,
} from "../_shared/supabase.ts";
import { isMemberFilePath } from "../_shared/storagePath.ts";
import { parseGenerateMusicRequest } from "./request.ts";

// Supabase Edge Runtime 제공: 응답 후에도 작업이 끝날 때까지 함수 실행 유지
declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const COVERS_BUCKET = "covers";
const DEFAULT_IMAGE_MIME_TYPE = "image/jpeg";
// Postgres unique 제약 위반 (같은 앨범 음악 행 동시 생성)
const UNIQUE_VIOLATION_CODE = "23505";

const MusicStatus = {
  creating: "CREATING",
  failed: "FAILED",
} as const;

interface AlbumRow {
  id: number;
  member_id: string;
  title: string | null;
  region: string;
  comment: string | null;
  cover_image_path: string;
}

interface GenerationConfig {
  geminiApiKey: string;
  geminiModel: string;
  sunoApiKey: string;
  sunoModel: string;
  callBackUrl: string;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return errorResponse(HttpStatus.methodNotAllowed, "Method not allowed");
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization) {
    return errorResponse(HttpStatus.unauthorized, "Missing authorization");
  }

  let config: GenerationConfig;
  try {
    config = loadGenerationConfig();
  } catch (error) {
    console.error("[generate-music] config error", error);
    return errorResponse(
      HttpStatus.internalServerError,
      "Server misconfigured",
    );
  }

  const userClient = createUserClient(authorization);
  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) {
    return errorResponse(HttpStatus.unauthorized, "Invalid authorization");
  }

  const request = parseGenerateMusicRequest(await readJson(req));
  if (!request) {
    return errorResponse(HttpStatus.badRequest, "Invalid request");
  }

  // 본인 앨범만 조회됨 (RLS)
  const { data: album, error: albumError } = await userClient
    .from("album")
    .select("id,member_id,title,region,comment,cover_image_path")
    .eq("id", request.albumId)
    .maybeSingle<AlbumRow>();
  if (albumError) {
    console.error("[generate-music] album lookup failed", albumError);
    return errorResponse(HttpStatus.internalServerError, "Album lookup failed");
  }
  if (!album) {
    return errorResponse(HttpStatus.notFound, "Album not found");
  }
  // 커버 경로는 회원이 직접 저장하는 값이라 본인 폴더의 파일인지 확인 후 분석에 사용
  if (!isMemberFilePath(album.cover_image_path, album.member_id)) {
    return errorResponse(HttpStatus.badRequest, "Invalid cover image");
  }

  const admin = createAdminClient();
  const started = await markMusicCreating(
    admin,
    album,
    request.genre,
    request.vocalGender,
  );
  if (started === "conflict") {
    return errorResponse(HttpStatus.conflict, "Music is already being created");
  }
  if (started === "error") {
    return errorResponse(
      HttpStatus.internalServerError,
      "Failed to start music generation",
    );
  }

  EdgeRuntime.waitUntil(
    (async () => {
      // 생성 중 알림이 실패 알림보다 먼저 저장되도록 순서대로 처리
      if (started === "created") {
        await notifyMusicStatus(
          admin,
          { albumId: album.id, memberId: album.member_id },
          "creating",
        );
      }
      await generateMusic(
        admin,
        config,
        album,
        request.genre,
        request.vocalGender,
      );
    })(),
  );
  return jsonResponse(HttpStatus.accepted, { albumId: album.id });
});

// MARK: - Start

// 음악 상태를 생성 중으로 저장
// - 처음 생성이면 행 추가(created), 재생성이면 기존 행 갱신(regenerated) (이전 음악 파일 경로는 완료 시 정리하도록 유지)
// - 이미 생성 중이면 conflict
async function markMusicCreating(
  admin: SupabaseClient,
  album: AlbumRow,
  genre: Genre,
  vocalGender: VocalGender,
): Promise<"created" | "regenerated" | "conflict" | "error"> {
  const values = {
    genre,
    with_lyrics: hasLyrics(genre),
    vocal_gender: vocalGender,
    status: MusicStatus.creating,
    task_id: null,
    lyrics: null,
  };

  const { data: existing, error: lookupError } = await admin
    .from("album_music")
    .select("id")
    .eq("album_id", album.id)
    .maybeSingle();
  if (lookupError) {
    console.error("[generate-music] music lookup failed", lookupError);
    return "error";
  }

  if (!existing) {
    const { error } = await admin
      .from("album_music")
      .insert({ album_id: album.id, member_id: album.member_id, ...values });
    if (error?.code === UNIQUE_VIOLATION_CODE) {
      return "conflict";
    }
    if (error) {
      console.error("[generate-music] music insert failed", error);
      return "error";
    }
    return "created";
  }

  // 생성 중이 아닌 행만 갱신해 동시 요청 중 하나만 시작되게 함
  const { data: updated, error } = await admin
    .from("album_music")
    .update(values)
    .eq("album_id", album.id)
    .neq("status", MusicStatus.creating)
    .select("id");
  if (error) {
    console.error("[generate-music] music update failed", error);
    return "error";
  }
  return updated.length > 0 ? "regenerated" : "conflict";
}

// MARK: - Background

async function generateMusic(
  admin: SupabaseClient,
  config: GenerationConfig,
  album: AlbumRow,
  genre: Genre,
  vocalGender: VocalGender,
): Promise<void> {
  try {
    const cover = await downloadCover(admin, album.cover_image_path);
    const analysis = await analyzeCoverImage(
      { apiKey: config.geminiApiKey, model: config.geminiModel },
      cover,
      {
        region: album.region,
        genre,
        vocalGender,
        comment: album.comment ?? "",
      },
    );
    const taskId = await requestMusicGeneration(config.sunoApiKey, {
      model: config.sunoModel,
      callBackUrl: config.callBackUrl,
      genre,
      vocalGender,
      analysis,
    });

    // 콜백 매칭에 필요한 작업 식별자를 먼저 저장
    await throwIfError(
      admin
        .from("album_music")
        .update({
          task_id: taskId,
          lyrics: hasLyrics(genre) ? analysis.lyrics : null,
        })
        .eq("album_id", album.id),
    );
    console.log(`[generate-music] requested albumId=${album.id}`);

    await saveAnalyzedTitle(admin, album, analysis.title);
  } catch (error) {
    console.error(`[generate-music] failed albumId=${album.id}`, error);
    const failed = await markMusicFailed(admin, album.id);
    if (failed) {
      await notifyMusicStatus(
        admin,
        { albumId: album.id, memberId: failed.member_id },
        failed.music_path ? "regenerationFailed" : "failed",
      );
    }
  }
}

// 처음 생성할 때만 분석 제목 저장
// - 재생성이거나 그 사이 사용자가 제목을 저장했다면 사용자 제목 유지
// - 음악 생성 요청은 이미 끝났으므로 제목 저장에 실패해도 음악 상태는 그대로 둠
// - 앱과 같은 기준으로 빈 문자열도 제목 없음으로 봄
async function saveAnalyzedTitle(
  admin: SupabaseClient,
  album: AlbumRow,
  title: string,
): Promise<void> {
  if (album.title) {
    return;
  }
  const { error } = await admin
    .from("album")
    .update({ title })
    .eq("id", album.id)
    .or('title.is.null,title.eq.""');
  if (error) {
    console.error(
      `[generate-music] title save failed albumId=${album.id}`,
      error,
    );
  }
}

interface FailedMusicRow {
  member_id: string;
  music_path: string | null;
}

// 작업 식별자를 저장하기 전의 생성 중 음악만 실패로 반영하고 바뀐 행 반환
// (콜백으로 이미 반영된 결과나 다른 요청의 생성 상태는 유지, 바뀐 행이 없으면 null)
async function markMusicFailed(
  admin: SupabaseClient,
  albumId: number,
): Promise<FailedMusicRow | null> {
  const { data, error } = await admin
    .from("album_music")
    .update({ status: MusicStatus.failed })
    .eq("album_id", albumId)
    .eq("status", MusicStatus.creating)
    .is("task_id", null)
    .select("member_id,music_path")
    .returns<FailedMusicRow[]>();
  if (error) {
    console.error("[generate-music] failed to mark failure", error);
    return null;
  }
  return data[0] ?? null;
}

async function downloadCover(
  admin: SupabaseClient,
  path: string,
): Promise<CoverImage> {
  const { data, error } = await admin.storage.from(COVERS_BUCKET).download(
    path,
  );
  if (error || !data) {
    throw error ?? new Error("Cover image not found");
  }
  return {
    bytes: new Uint8Array(await data.arrayBuffer()),
    mimeType: data.type || DEFAULT_IMAGE_MIME_TYPE,
  };
}

// MARK: - Helpers

function loadGenerationConfig(): GenerationConfig {
  return {
    geminiApiKey: requireEnv("GEMINI_API_KEY"),
    geminiModel: requireEnv("GEMINI_MODEL"),
    sunoApiKey: requireEnv("SUNO_API_KEY"),
    sunoModel: requireEnv("SUNO_MODEL"),
    callBackUrl: buildSunoCallbackUrl(
      requireEnv("SUPABASE_URL"),
      requireEnv("SUNO_CALLBACK_TOKEN"),
    ),
  };
}

async function readJson(req: Request): Promise<unknown> {
  try {
    return await req.json();
  } catch {
    return null;
  }
}

async function throwIfError(
  query: PromiseLike<{ error: unknown }>,
): Promise<void> {
  const { error } = await query;
  if (error) {
    throw error;
  }
}
