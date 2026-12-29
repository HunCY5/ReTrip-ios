// 음악 생성 요청 검증 (장르·보컬 조합이 DB 제약과 같은 기준인지)

import { assertEquals } from "jsr:@std/assert@1";
import { parseGenerateMusicRequest } from "../generate-music/request.ts";

const ALBUM_ID = 42;

Deno.test("가사 포함 장르 + 보컬 성별 -> 요청 값 반환", () => {
  assertEquals(
    parseGenerateMusicRequest({
      albumId: ALBUM_ID,
      genre: "K_POP",
      vocalGender: "F",
    }),
    { albumId: ALBUM_ID, genre: "K_POP", vocalGender: "F", language: "ko" },
  );
});

Deno.test("연주곡 장르 + 보컬 없음 -> 요청 값 반환", () => {
  assertEquals(
    parseGenerateMusicRequest({
      albumId: ALBUM_ID,
      genre: "JAZZ_NO_VOCAL",
      vocalGender: "N",
    }),
    {
      albumId: ALBUM_ID,
      genre: "JAZZ_NO_VOCAL",
      vocalGender: "N",
      language: "ko",
    },
  );
});

Deno.test("가사 포함 장르인데 보컬 없음 -> null", () => {
  assertEquals(
    parseGenerateMusicRequest({
      albumId: ALBUM_ID,
      genre: "BALLAD",
      vocalGender: "N",
    }),
    null,
  );
});

Deno.test("연주곡 장르인데 보컬 성별 지정 -> null", () => {
  assertEquals(
    parseGenerateMusicRequest({
      albumId: ALBUM_ID,
      genre: "LO_FI",
      vocalGender: "M",
    }),
    null,
  );
});

Deno.test("앨범 id가 정수가 아니거나 0 이하 -> null", () => {
  for (const albumId of ["42", 1.5, 0, -1, undefined]) {
    assertEquals(
      parseGenerateMusicRequest({ albumId, genre: "POP", vocalGender: "M" }),
      null,
    );
  }
});

Deno.test("모르는 장르·보컬 값이거나 본문이 없음 -> null", () => {
  assertEquals(
    parseGenerateMusicRequest({
      albumId: ALBUM_ID,
      genre: "TRAP",
      vocalGender: "M",
    }),
    null,
  );
  assertEquals(
    parseGenerateMusicRequest({
      albumId: ALBUM_ID,
      genre: "POP",
      vocalGender: "X",
    }),
    null,
  );
  assertEquals(parseGenerateMusicRequest(null), null);
});

Deno.test("앱 언어: 영어만 영어, 없거나 알 수 없는 값은 한국어", () => {
  const languageOf = (language: unknown) =>
    parseGenerateMusicRequest({
      albumId: ALBUM_ID,
      genre: "POP",
      vocalGender: "M",
      language,
    })?.language;

  assertEquals(languageOf("en"), "en");
  for (const language of ["ko", "ja", undefined, 1]) {
    assertEquals(languageOf(language), "ko");
  }
});
