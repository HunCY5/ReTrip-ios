// 일시적인 실패 재시도와 완료 반영 규칙

import { assertEquals } from "jsr:@std/assert@1";
import { retryWhile } from "../_shared/retry.ts";
import {
  completableMusicFilter,
  musicFileName,
} from "../suno-callback/completion.ts";

const OPTIONS = { attempts: 3, delayMs: 0 };

// 정해진 결과를 순서대로 돌려주는 작업과 호출 횟수
function sequence(results: string[]) {
  let calls = 0;
  const operation = () => Promise.resolve(results[calls++]);
  return { operation, calls: () => calls };
}

Deno.test("첫 시도가 성공하면 다시 시도하지 않음", async () => {
  const { operation, calls } = sequence(["ok"]);

  assertEquals(
    await retryWhile(operation, (r) => r === "error", OPTIONS),
    "ok",
  );
  assertEquals(calls(), 1);
});

Deno.test("실패 후 성공하면 성공 결과 반환", async () => {
  const { operation, calls } = sequence(["error", "ok"]);

  assertEquals(
    await retryWhile(operation, (r) => r === "error", OPTIONS),
    "ok",
  );
  assertEquals(calls(), 2);
});

Deno.test("정해진 횟수까지 실패하면 마지막 실패 결과 반환", async () => {
  const { operation, calls } = sequence(["error", "error", "error", "ok"]);

  assertEquals(
    await retryWhile(operation, (r) => r === "error", OPTIONS),
    "error",
  );
  assertEquals(calls(), 3);
});

Deno.test("완료 반영 대상: 미완료 음악이거나 이 콜백이 저장한 파일로 완료된 음악", () => {
  assertEquals(
    completableMusicFilter("member-id/track.mp3"),
    'status.neq.COMPLETED,music_path.eq."member-id/track.mp3"',
  );
});

Deno.test("음악 파일 이름: 같은 작업은 항상 같은 이름", () => {
  assertEquals(musicFileName("5c79c3d2-task_01"), "5c79c3d2-task_01.mp3");
  assertEquals(
    musicFileName("5c79c3d2-task_01"),
    musicFileName("5c79c3d2-task_01"),
  );
});

Deno.test("음악 파일 이름: 경로에 쓸 수 없는 작업 식별자는 null", () => {
  for (const taskId of ["", "../other", "a/b", "task id", "task.mp3"]) {
    assertEquals(musicFileName(taskId), null);
  }
});
