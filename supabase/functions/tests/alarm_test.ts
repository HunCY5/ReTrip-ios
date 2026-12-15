// 음악 생성 단계별 알림 문구와 앱 푸시 데이터

import { assertEquals } from "jsr:@std/assert@1";
import {
  AlarmType,
  buildAlarmContent,
  buildPushPayload,
} from "../_shared/alarm.ts";

const ALBUM_ID = 42;

Deno.test("알림 문구: 생성 중", () => {
  assertEquals(buildAlarmContent("creating", null), {
    alarmType: AlarmType.creating,
    title: "앨범을 생성하는 중입니다.",
    description: "나만의 음악이 곧 탄생합니다. 완료되면 바로 알려드릴게요.",
    isRegeneration: false,
  });
});

Deno.test("알림 문구: 완료 (앨범 제목 앞뒤 공백 제거 후 포함)", () => {
  const content = buildAlarmContent("completed", "  제주의 여름  ");

  assertEquals(content.alarmType, AlarmType.completed);
  assertEquals(content.title, "앨범 생성 완료!");
  assertEquals(
    content.description,
    "세상에 하나뿐인 '제주의 여름'가 완성되었습니다. 지금 바로 완성된 음악을 감상해 보세요.",
  );
  assertEquals(content.isRegeneration, false);
});

Deno.test("알림 문구: 완료, 앨범 제목 없음", () => {
  const expected =
    "세상에 하나뿐인 앨범이 완성되었습니다. 지금 바로 완성된 음악을 감상해 보세요.";

  assertEquals(buildAlarmContent("completed", null).description, expected);
  assertEquals(buildAlarmContent("completed", "   ").description, expected);
});

Deno.test("알림 문구: 처음 생성 실패", () => {
  assertEquals(buildAlarmContent("failed", null), {
    alarmType: AlarmType.failed,
    title: "앨범 생성에 실패했습니다",
    description: "앨범 만들기를 다시 시도해 주세요.",
    isRegeneration: false,
  });
});

Deno.test("알림 문구: 재생성 실패 (이전 음악 유지 안내)", () => {
  assertEquals(buildAlarmContent("regenerationFailed", null), {
    alarmType: AlarmType.failed,
    title: "음악 재생성에 실패했습니다",
    description:
      "이전 음악은 그대로 들을 수 있어요. 앨범 수정에서 다시 시도해 주세요.",
    isRegeneration: true,
  });
});

Deno.test("푸시 데이터: 알림 종류·앨범·재생성 여부 전달", () => {
  assertEquals(
    buildPushPayload(buildAlarmContent("failed", null), ALBUM_ID),
    { type: "FAILED", data: { albumId: ALBUM_ID, isRegeneration: false } },
  );
  assertEquals(
    buildPushPayload(buildAlarmContent("regenerationFailed", null), ALBUM_ID),
    { type: "FAILED", data: { albumId: ALBUM_ID, isRegeneration: true } },
  );
  assertEquals(
    buildPushPayload(buildAlarmContent("completed", "제목"), ALBUM_ID),
    { type: "COMPLETED", data: { albumId: ALBUM_ID, isRegeneration: false } },
  );
});
