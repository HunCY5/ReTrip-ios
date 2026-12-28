// 문의 함수
// - 로그인한 회원의 문의를 저장하고 바로 응답, 이후 운영자에게 디스코드로 알림
// - 회원당 하루 문의 횟수를 제한해 알림 채널이 도배되지 않게 함 (횟수 확인과 저장은 DB 함수에서 한 번에 처리)

import { errorResponse, HttpStatus, jsonResponse } from "../_shared/http.ts";
import { createUserClient } from "../_shared/supabase.ts";
import { notifyInquiry } from "./notification.ts";
import { parseInquiryRequest } from "./request.ts";

// Supabase Edge Runtime 제공: 응답 후에도 작업이 끝날 때까지 함수 실행 유지
declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void };

const WEBHOOK_URL_ENV = "DISCORD_INQUIRY_WEBHOOK_URL";
// create_inquiry에서 하루 문의 횟수를 넘었을 때의 오류 코드
const TOO_MANY_INQUIRIES_CODE = "PT429";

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

  const request = parseInquiryRequest(await readJson(req));
  if (!request) {
    return errorResponse(HttpStatus.badRequest, "Invalid request");
  }

  // 본인 문의로 저장되는지는 DB 함수에서 확인
  const { data: inquiryId, error } = await userClient
    .rpc("create_inquiry", {
      p_category: request.category,
      p_reply_email: request.replyEmail,
      p_content: request.content,
      p_app_version: request.appVersion,
      p_os_version: request.osVersion,
      p_device_model: request.deviceModel,
    });
  if (error?.code === TOO_MANY_INQUIRIES_CODE) {
    return errorResponse(HttpStatus.tooManyRequests, "Too many inquiries");
  }
  if (error) {
    // 오류 상세에는 저장하려던 이메일과 내용이 포함될 수 있어 코드만 기록
    console.error("[send-inquiry] save failed", error.code);
    return errorResponse(HttpStatus.internalServerError, "Inquiry save failed");
  }

  EdgeRuntime.waitUntil(
    notifyInquiry(Deno.env.get(WEBHOOK_URL_ENV), {
      id: inquiryId,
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
