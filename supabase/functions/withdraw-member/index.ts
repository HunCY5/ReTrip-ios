// 회원 탈퇴 함수
// - 로그인한 회원 본인만 탈퇴
// - Apple 로그인 회원은 데이터를 지우기 전에 Apple 토큰부터 해지 (실패하면 아무것도 지우지 않음)
// - 저장 파일(커버·로그 사진·음악)을 지운 뒤 인증 계정을 삭제해 회원 데이터 전체 삭제
//   (회원·앨범·음악·로그·알림·기기 행은 인증 계정 삭제 시 연쇄 삭제)
// - 파일을 먼저 지워 계정 삭제 후 주인 없는 공개 파일이 남지 않도록 함, 중간에 실패하면 다시 요청해 이어서 처리

import type { SupabaseClient, User } from "jsr:@supabase/supabase-js@2";
import {
  AppleRevokeError,
  type AppleSignInConfig,
  parseAllowedClientIds,
  revokeAppleToken,
} from "../_shared/apple.ts";
import { errorResponse, HttpStatus, jsonResponse } from "../_shared/http.ts";
import { memberFolder } from "../_shared/storagePath.ts";
import {
  createAdminClient,
  createUserClient,
  requireEnv,
} from "../_shared/supabase.ts";
import { parseAppleRevokeRequest } from "./request.ts";

const APPLE_PROVIDER = "apple";
// 회원 파일이 저장되는 버킷
const MEMBER_FILE_BUCKETS = ["covers", "log-images", "music"] as const;
// 목록 조회·삭제 한 번에 처리할 파일 수
const FILE_BATCH_SIZE = 1_000;
// 삭제가 반영되지 않아 같은 목록이 반복될 때 멈추기 위한 최대 반복 횟수
const MAX_FILE_BATCHES = 100;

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
  const user = userData.user;

  // 1. Apple 로그인 회원: 토큰 해지
  const appleSubject = findAppleSubject(user);
  if (appleSubject) {
    const request = parseAppleRevokeRequest(await readJson(req));
    if (!request) {
      return errorResponse(HttpStatus.badRequest, "Missing Apple credential");
    }
    let config: AppleSignInConfig;
    try {
      config = loadAppleSignInConfig();
    } catch (error) {
      console.error("[withdraw-member] config error", error);
      return errorResponse(
        HttpStatus.internalServerError,
        "Server misconfigured",
      );
    }
    try {
      await revokeAppleToken(config, {
        clientId: request.clientId,
        authorizationCode: request.authorizationCode,
        expectedSubject: appleSubject,
      });
    } catch (error) {
      console.error("[withdraw-member] apple revoke failed", error);
      const isInvalidRequest = error instanceof AppleRevokeError &&
        error.kind === "invalidRequest";
      return isInvalidRequest
        ? errorResponse(HttpStatus.badRequest, "Invalid Apple credential")
        : errorResponse(HttpStatus.badGateway, "Apple revoke failed");
    }
  }

  const admin = createAdminClient();

  // 2. 저장 파일 삭제
  try {
    for (const bucket of MEMBER_FILE_BUCKETS) {
      await removeMemberFiles(admin, bucket, user.id);
    }
  } catch (error) {
    console.error("[withdraw-member] file removal failed", error);
    return errorResponse(
      HttpStatus.internalServerError,
      "File removal failed",
    );
  }

  // 3. 인증 계정 삭제 (회원 데이터 연쇄 삭제)
  const { error: deleteError } = await admin.auth.admin.deleteUser(user.id);
  if (deleteError) {
    console.error("[withdraw-member] user deletion failed", deleteError);
    return errorResponse(
      HttpStatus.internalServerError,
      "User deletion failed",
    );
  }

  console.log(
    `[withdraw-member] deleted provider=${appleSubject ? "apple" : "other"}`,
  );
  return jsonResponse(HttpStatus.ok, { deleted: true });
});

// MARK: - Private

// 회원에 연결된 Apple 계정 식별자 (Apple 로그인 회원이 아니면 null)
function findAppleSubject(user: User): string | null {
  const identity = user.identities?.find((item) =>
    item.provider === APPLE_PROVIDER
  );
  if (!identity) {
    return null;
  }
  const subject = identity.identity_data?.["sub"];
  if (typeof subject === "string" && subject) {
    return subject;
  }
  return identity.id || null;
}

function loadAppleSignInConfig(): AppleSignInConfig {
  const allowedClientIds = parseAllowedClientIds(
    requireEnv("APPLE_CLIENT_IDS"),
  );
  if (allowedClientIds.length === 0) {
    throw new Error("APPLE_CLIENT_IDS is empty");
  }
  return {
    teamId: requireEnv("APPLE_TEAM_ID"),
    keyId: requireEnv("APPLE_SIGN_IN_KEY_ID"),
    privateKey: requireEnv("APPLE_SIGN_IN_PRIVATE_KEY"),
    allowedClientIds,
  };
}

// 버킷 안의 회원 폴더 파일을 모두 삭제
// - 지운 만큼 목록이 줄어드므로 매번 처음부터 다시 조회
async function removeMemberFiles(
  admin: SupabaseClient,
  bucket: string,
  memberId: string,
): Promise<void> {
  const folder = memberFolder(memberId);
  for (let batch = 0; batch < MAX_FILE_BATCHES; batch++) {
    const { data: files, error: listError } = await admin.storage
      .from(bucket)
      .list(folder, { limit: FILE_BATCH_SIZE });
    if (listError) {
      throw listError;
    }
    const paths = (files ?? []).map((file) => `${folder}/${file.name}`);
    if (paths.length === 0) {
      return;
    }
    const { data: removed, error: removeError } = await admin.storage
      .from(bucket)
      .remove(paths);
    if (removeError) {
      throw removeError;
    }
    if (!removed || removed.length === 0) {
      throw new Error(`No files removed in ${bucket}`);
    }
  }
  throw new Error(`Too many files in ${bucket}`);
}

async function readJson(req: Request): Promise<unknown> {
  try {
    return await req.json();
  } catch {
    return null;
  }
}
