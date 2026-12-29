// 음악 생성 알림 저장과 푸시 발송
// - 알림 목록에 보일 알림을 저장한 뒤 회원의 등록 기기로 푸시 발송
// - 더 이상 쓸 수 없는 기기 토큰은 기기 등록에서 정리
// - 알림 처리에 실패해도 로그만 남기고 음악 상태 처리에는 영향 주지 않음

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import {
  fetchAccessToken,
  parseServiceAccount,
  type PushContent,
  sendPush,
  type ServiceAccount,
} from "./fcm.ts";
import { DEFAULT_LANGUAGE, type Language, parseLanguage } from "./language.ts";
import { requireEnv } from "./supabase.ts";

const ALARM_TABLE = "alarm";
const ALBUM_TABLE = "album";
const MEMBER_DEVICE_TABLE = "member_device";
const SERVICE_ACCOUNT_ENV = "FIREBASE_SERVICE_ACCOUNT";

// 알림 종류 (DB alarm_type, 앱 푸시 type과 같은 값)
export const AlarmType = {
  creating: "CREATING",
  completed: "COMPLETED",
  failed: "FAILED",
} as const;

export type AlarmType = typeof AlarmType[keyof typeof AlarmType];

// 알림을 보내는 음악 생성 단계 (재생성 시작은 알림 없음)
export type MusicAlarmKind =
  | "creating"
  | "completed"
  | "failed"
  | "regenerationFailed";

export interface AlarmContent {
  alarmType: AlarmType;
  title: string;
  description: string;
  isRegeneration: boolean;
}

export interface MusicAlarmTarget {
  albumId: number;
  memberId: string;
}

// MARK: - Content

interface AlarmText {
  title: string;
  description: string;
}

// 언어별 알림 문구 (완료 문구는 앨범 제목이 있으면 포함, 앱의 알림 목록 문구와 같은 내용)
const ALARM_TEXTS: Record<
  Language,
  Record<MusicAlarmKind, (albumTitle: string | null) => AlarmText>
> = {
  ko: {
    creating: () => ({
      title: "앨범을 생성하는 중입니다.",
      description: "나만의 음악이 곧 탄생합니다. 완료되면 바로 알려드릴게요.",
    }),
    completed: (albumTitle) => ({
      title: "앨범 생성 완료!",
      description: `세상에 하나뿐인 ${
        albumTitle ? `'${albumTitle}'가` : "앨범이"
      } 완성되었습니다. 지금 바로 완성된 음악을 감상해 보세요.`,
    }),
    failed: () => ({
      title: "앨범 생성에 실패했습니다",
      description: "앨범 만들기를 다시 시도해 주세요.",
    }),
    regenerationFailed: () => ({
      title: "음악 재생성에 실패했습니다",
      description:
        "이전 음악은 그대로 들을 수 있어요. 앨범 수정에서 다시 시도해 주세요.",
    }),
  },
  en: {
    creating: () => ({
      title: "Creating your album",
      description:
        "Your own music is on its way. We'll let you know as soon as it's ready.",
    }),
    completed: (albumTitle) => ({
      title: "Your album is ready!",
      description: `Your one-of-a-kind ${
        albumTitle ? `'${albumTitle}'` : "album"
      } is complete. Listen to your music now.`,
    }),
    failed: () => ({
      title: "Couldn't create your album",
      description: "Please try creating the album again.",
    }),
    regenerationFailed: () => ({
      title: "Couldn't recreate your music",
      description:
        "You can still listen to your previous music. Try again from Edit Album.",
    }),
  },
};

const ALARM_TYPES: Record<MusicAlarmKind, AlarmType> = {
  creating: AlarmType.creating,
  completed: AlarmType.completed,
  failed: AlarmType.failed,
  regenerationFailed: AlarmType.failed,
};

// 단계와 언어에 맞는 알림 내용
export function buildAlarmContent(
  kind: MusicAlarmKind,
  albumTitle: string | null,
  language: Language = DEFAULT_LANGUAGE,
): AlarmContent {
  return {
    alarmType: ALARM_TYPES[kind],
    ...ALARM_TEXTS[language][kind](albumTitle?.trim() || null),
    isRegeneration: kind === "regenerationFailed",
  };
}

// 앱이 해석하는 푸시 데이터 (type + data.albumId)
export function buildPushPayload(
  content: AlarmContent,
  albumId: number,
): Record<string, unknown> {
  return {
    type: content.alarmType,
    data: { albumId, isRegeneration: content.isRegeneration },
  };
}

// 기기 언어에 맞는 푸시 내용
export function buildPushContent(
  kind: MusicAlarmKind,
  albumTitle: string | null,
  albumId: number,
  language: Language,
): PushContent {
  const content = buildAlarmContent(kind, albumTitle, language);
  return {
    title: content.title,
    body: content.description,
    payload: buildPushPayload(content, albumId),
  };
}

// MARK: - Notify

// 알림 저장 -> 등록 기기로 푸시 발송 (알림 저장에 실패해도 푸시는 시도)
// - 저장하는 문구는 저장된 문구를 그대로 보여 주는 이전 버전 앱을 위해 한국어로 유지
// - 푸시는 기기마다 등록된 언어로 발송
export async function notifyMusicStatus(
  admin: SupabaseClient,
  target: MusicAlarmTarget,
  kind: MusicAlarmKind,
): Promise<void> {
  try {
    const albumTitle = kind === "completed"
      ? await fetchAlbumTitle(admin, target.albumId)
      : null;
    const content = buildAlarmContent(kind, albumTitle);

    const { error } = await admin.from(ALARM_TABLE).insert({
      member_id: target.memberId,
      title: content.title,
      description: content.description,
      alarm_type: content.alarmType,
      album_id: target.albumId,
      is_regeneration: content.isRegeneration,
    });
    if (error) {
      console.error(
        `[alarm] save failed albumId=${target.albumId} type=${content.alarmType}`,
        error,
      );
    }

    await sendToMemberDevices(
      admin,
      target.memberId,
      (language) =>
        buildPushContent(kind, albumTitle, target.albumId, language),
    );
  } catch (error) {
    console.error(`[alarm] notify failed albumId=${target.albumId}`, error);
  }
}

// MARK: - Private

async function fetchAlbumTitle(
  admin: SupabaseClient,
  albumId: number,
): Promise<string | null> {
  const { data, error } = await admin
    .from(ALBUM_TABLE)
    .select("title")
    .eq("id", albumId)
    .maybeSingle<{ title: string | null }>();
  if (error) {
    console.error(
      `[alarm] album title lookup failed albumId=${albumId}`,
      error,
    );
    return null;
  }
  return data?.title ?? null;
}

interface MemberDeviceRow {
  id: number;
  fcm_token: string;
  language: string;
}

// 회원의 모든 등록 기기로 발송하고, 쓸 수 없는 토큰의 기기는 정리
async function sendToMemberDevices(
  admin: SupabaseClient,
  memberId: string,
  contentFor: (language: Language) => PushContent,
): Promise<void> {
  const { data: devices, error } = await admin
    .from(MEMBER_DEVICE_TABLE)
    .select("id,fcm_token,language")
    .eq("member_id", memberId)
    .returns<MemberDeviceRow[]>();
  if (error) {
    console.error("[alarm] device lookup failed", error);
    return;
  }
  if (!devices || devices.length === 0) {
    return;
  }

  const account = loadServiceAccount();
  const accessToken = await fetchAccessToken(account);
  const results = await Promise.all(
    devices.map((device) =>
      sendPush(
        accessToken,
        account.projectId,
        device.fcm_token,
        contentFor(parseLanguage(device.language)),
      )
    ),
  );

  const invalidDeviceIds = devices
    .filter((_, index) => results[index] === "invalidToken")
    .map((device) => device.id);
  if (invalidDeviceIds.length > 0) {
    const { error: deleteError } = await admin
      .from(MEMBER_DEVICE_TABLE)
      .delete()
      .in("id", invalidDeviceIds);
    if (deleteError) {
      console.error("[alarm] invalid device cleanup failed", deleteError);
    }
  }
  console.log(
    `[alarm] push sent=${
      results.filter((result) => result === "sent").length
    } invalid=${invalidDeviceIds.length} total=${devices.length}`,
  );
}

function loadServiceAccount(): ServiceAccount {
  return parseServiceAccount(requireEnv(SERVICE_ACCOUNT_ENV));
}
