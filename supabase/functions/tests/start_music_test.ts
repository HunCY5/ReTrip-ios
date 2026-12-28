// 음악 생성 시작 결과별 처리 (하루 횟수 초과, 이미 생성 중, 오류)

import { assertEquals } from "jsr:@std/assert@1";
import { stub } from "jsr:@std/testing@1/mock";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { startMusicCreation, startRejection } from "../generate-music/start.ts";

const TARGET = { albumId: 42, memberId: "member-id" };

// 정해진 결과를 돌려주고 호출 인자를 기록하는 DB 클라이언트
function fakeAdmin(result: { data: unknown; error: unknown }) {
  const calls: { name: string; params: unknown }[] = [];
  const admin = {
    rpc: (name: string, params: unknown) => {
      calls.push({ name, params });
      return Promise.resolve(result);
    },
  } as unknown as Pick<SupabaseClient, "rpc">;
  return { admin, calls };
}

Deno.test("생성 시작: 앨범·회원·장르·가사 여부·보컬을 전달하고 결과 반환", async () => {
  for (
    const result of ["created", "regenerated", "conflict", "limited"] as const
  ) {
    const { admin, calls } = fakeAdmin({ data: result, error: null });
    assertEquals(await startMusicCreation(admin, TARGET, "K_POP", "F"), result);
    assertEquals(calls, [{
      name: "start_music_generation",
      params: {
        p_album_id: 42,
        p_member_id: "member-id",
        p_genre: "K_POP",
        p_with_lyrics: true,
        p_vocal_gender: "F",
      },
    }]);
  }
});

Deno.test("생성 시작: 연주곡 장르는 가사 없음으로 전달", async () => {
  const { admin, calls } = fakeAdmin({ data: "created", error: null });
  await startMusicCreation(admin, TARGET, "LO_FI", "N");
  assertEquals(
    (calls[0].params as Record<string, unknown>).p_with_lyrics,
    false,
  );
});

Deno.test("생성 시작: DB 오류나 모르는 결과 -> error", async () => {
  const errorStub = stub(console, "error", () => {});
  try {
    for (
      const result of [
        { data: null, error: { code: "XX000" } },
        { data: "unknown", error: null },
        { data: null, error: null },
      ]
    ) {
      const { admin } = fakeAdmin(result);
      assertEquals(
        await startMusicCreation(admin, TARGET, "POP", "M"),
        "error",
      );
    }
  } finally {
    errorStub.restore();
  }
});

Deno.test("시작했으면 거절 응답 없음, 시작하지 못했으면 사유별 상태 코드", () => {
  assertEquals(startRejection("created"), null);
  assertEquals(startRejection("regenerated"), null);
  assertEquals(startRejection("conflict")?.status, 409);
  assertEquals(startRejection("limited")?.status, 429);
  assertEquals(startRejection("error")?.status, 500);
});
