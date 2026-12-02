// 회원 폴더 경로 규칙 (커버 사진 소유 확인, 음악 파일 저장 경로)

import { assertEquals } from "jsr:@std/assert@1";
import { isMemberFilePath, memberFilePath } from "../_shared/storagePath.ts";

const MEMBER_ID = "0F8E2A4C-1B3D-4E5F-8A9B-C0D1E2F3A4B5";
const MEMBER_FOLDER = MEMBER_ID.toLowerCase();
const OTHER_MEMBER_FOLDER = "11111111-2222-3333-4444-555555555555";

Deno.test("회원 폴더 경로: 회원 id를 소문자 폴더로 사용", () => {
  assertEquals(
    memberFilePath(MEMBER_ID, "track.mp3"),
    `${MEMBER_FOLDER}/track.mp3`,
  );
});

Deno.test("본인 폴더의 파일만 회원 파일로 인정", () => {
  assertEquals(isMemberFilePath(`${MEMBER_FOLDER}/cover.jpg`, MEMBER_ID), true);
  assertEquals(
    isMemberFilePath(`${OTHER_MEMBER_FOLDER}/cover.jpg`, MEMBER_ID),
    false,
  );
});

Deno.test("폴더만 있거나 상위 폴더로 벗어나는 경로는 거절", () => {
  assertEquals(isMemberFilePath(`${MEMBER_FOLDER}/`, MEMBER_ID), false);
  assertEquals(isMemberFilePath(MEMBER_FOLDER, MEMBER_ID), false);
  assertEquals(
    isMemberFilePath(
      `${MEMBER_FOLDER}/../${OTHER_MEMBER_FOLDER}/cover.jpg`,
      MEMBER_ID,
    ),
    false,
  );
  assertEquals(
    isMemberFilePath(`${MEMBER_FOLDER}-evil/cover.jpg`, MEMBER_ID),
    false,
  );
});
