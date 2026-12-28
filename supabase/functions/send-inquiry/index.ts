// 문의 함수
// - 로그인한 회원의 문의를 저장하고 바로 응답, 이후 운영자에게 디스코드로 알림
// - 회원당 하루 문의 횟수를 제한해 알림 채널이 도배되지 않게 함
// - 앱에는 문의 테이블 권한이 없으므로 로그인 확인 후 서비스 권한으로 저장

import { errorResponse, HttpStatus, jsonResponse } from "../_shared/http.ts";
import { createAdminClient, createUserClient } from "../_shared/supabase.ts";
import { notifyInquiry } from "./notification.ts";
import { parseInquiryRequest } from "./request.ts";

// Supabase Edge Runtime 제공: 응답 후에도 작업이 끝날 때까지 함수 실행 유지
declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const INQUIRY_TABLE = "inquiry";
const WEBHOOK_URL_ENV = "DISCORD_INQUIRY_WEBHOOK_URL";
// 회원당 최근 24시간 동안 보낼 수 있는 문의 수
const MAX_INQUIRIES_PER_DAY = 10;
const DAY_MS = 24 * 60 * 60 * 1_000;

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return errorResponse(HttpStatus.methodNotAllowed, "Method not allowed");
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization) {
    return errorResponse(HttpStatus.unauthorized, "Missing authorization");
  }

  const { data: userData, error: userError } = await createUserClient(
    authorization,
  ).auth.getUser();
  if (userError || !userData.user) {
    return errorResponse(HttpStatus.unauthorized, "Invalid authorization");
  }
  const memberId = userData.user.id;

  const request = parseInquiryRequest(await readJson(req));
  if (!request) {
    return errorResponse(HttpStatus.badRequest, "Invalid request");
  }

  const admin = createAdminClient();
  const { count, error: countError } = await admin
    .from(INQUIRY_TABLE)
    .select("id", { count: "exact", head: true })
    .eq("member_id", memberId)
    .gte("created_at", new Date(Date.now() - DAY_MS).toISOString());
  if (countError || count === null) {
    console.error("[send-inquiry] count failed", countError?.code);
    return errorResponse(HttpStatus.internalServerError, "Inquiry save failed");
  }
  if (count >= MAX_INQUIRIES_PER_DAY) {
    return errorResponse(HttpStatus.tooManyRequests, "Too many inquiries");
  }

  const { data: inquiry, error } = await admin
    .from(INQUIRY_TABLE)
    .insert({
      member_id: memberId,
      category: request.category,
      reply_email: request.replyEmail,
      content: request.content,
      app_version: request.appVersion,
      os_version: request.osVersion,
      device_model: request.deviceModel,
    })
    .select("id")
    .single<{ id: number }>();
  if (error) {
    // 오류 상세에는 저장하려던 이메일과 내용이 포함될 수 있어 코드만 기록
    console.error("[send-inquiry] save failed", error.code);
    return errorResponse(HttpStatus.internalServerError, "Inquiry save failed");
  }

  EdgeRuntime.waitUntil(
    notifyInquiry(Deno.env.get(WEBHOOK_URL_ENV), {
      id: inquiry.id,
      category: request.category,
      appVersion: request.appVersion,
      receivedAt: new Date(),
    }),
  );
  return jsonResponse(HttpStatus.ok, { received: true });
});

async function readJson(req: Request): Promise<unknown> {
  try {
    return await req.json();
  } catch {
    return null;
  }
}
