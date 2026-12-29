// AI 음악 신고 함수
// - 로그인한 회원 본인 앨범의 음악만 신고
// - 신고를 저장하고 바로 응답, 새로 저장된 신고만 운영자에게 디스코드로 알림
// - 같은 음악을 다시 신고하면 사유만 바뀌므로 알림을 보내지 않음

import { errorResponse, HttpStatus, jsonResponse } from "../_shared/http.ts";
import { createUserClient } from "../_shared/supabase.ts";
import { notifyReport } from "./notification.ts";
import { parseReportMusicRequest } from "./request.ts";

// Supabase Edge Runtime 제공: 응답 후에도 작업이 끝날 때까지 함수 실행 유지
declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const WEBHOOK_URL_ENV = "DISCORD_REPORT_WEBHOOK_URL";
// report_album_music에서 신고할 음악이 없을 때의 오류 코드 (Postgres no_data_found)
const NOT_FOUND_CODE = "P0002";

interface SavedReport {
  report_id: number;
  is_new: boolean;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return errorResponse(HttpStatus.methodNotAllowed, "Method not allowed");
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization) {
    return errorResponse(HttpStatus.unauthorized, "Missing authorization");
  }

  const userClient = createUserClient(authorization);
  const { data: userData, error: userError } = await userClient.auth.getUser();
  if (userError || !userData.user) {
    return errorResponse(HttpStatus.unauthorized, "Invalid authorization");
  }

  const request = parseReportMusicRequest(await readJson(req));
  if (!request) {
    return errorResponse(HttpStatus.badRequest, "Invalid request");
  }

  // 본인 앨범인지는 DB 함수에서 확인
  const { data: report, error } = await userClient
    .rpc("report_album_music", {
      p_album_id: request.albumId,
      p_reason: request.reason,
    })
    .single<SavedReport>();
  if (error?.code === NOT_FOUND_CODE) {
    return errorResponse(HttpStatus.notFound, "Music not found");
  }
  if (error) {
    console.error("[report-music] save failed", error);
    return errorResponse(HttpStatus.internalServerError, "Report save failed");
  }

  if (report.is_new) {
    EdgeRuntime.waitUntil(
      notifyReport(Deno.env.get(WEBHOOK_URL_ENV), {
        id: report.report_id,
        reason: request.reason,
        reportedAt: new Date(),
      }),
    );
  }
  return jsonResponse(HttpStatus.ok, { reported: true });
});

async function readJson(req: Request): Promise<unknown> {
  try {
    return await req.json();
  } catch {
    return null;
  }
}
