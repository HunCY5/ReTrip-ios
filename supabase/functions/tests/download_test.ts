// 외부 파일 다운로드 제한 (https 주소, 크기 상한)

import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  downloadFile,
  isHttpsUrl,
  readBodyWithLimit,
} from "../_shared/download.ts";

const MAX_BYTES = 4;
const LIMITS = { timeoutMs: 1_000, maxBytes: MAX_BYTES };

function streamOf(...chunks: number[][]): ReadableStream<Uint8Array> {
  return new ReadableStream({
    start(controller) {
      for (const chunk of chunks) {
        controller.enqueue(new Uint8Array(chunk));
      }
      controller.close();
    },
  });
}

Deno.test("https 주소만 허용", () => {
  assertEquals(isHttpsUrl("https://cdn.example.com/track.mp3"), true);
  assertEquals(isHttpsUrl("http://cdn.example.com/track.mp3"), false);
  assertEquals(isHttpsUrl("file:///etc/passwd"), false);
  assertEquals(isHttpsUrl("not a url"), false);
});

Deno.test("https가 아닌 주소는 요청 없이 거절", async () => {
  await assertRejects(() =>
    downloadFile("http://169.254.169.254/latest", LIMITS)
  );
});

Deno.test("크기 상한 이내면 여러 조각을 이어 붙여 반환", async () => {
  const bytes = await readBodyWithLimit(
    new Response(streamOf([1, 2], [3, 4])),
    MAX_BYTES,
  );
  assertEquals(bytes, new Uint8Array([1, 2, 3, 4]));
});

Deno.test("받은 크기가 상한을 넘으면 중단", async () => {
  await assertRejects(() =>
    readBodyWithLimit(new Response(streamOf([1, 2, 3], [4, 5])), MAX_BYTES)
  );
});

Deno.test("Content-Length가 상한을 넘으면 본문을 읽기 전에 중단", async () => {
  await assertRejects(() =>
    readBodyWithLimit(
      new Response(streamOf([1]), { headers: { "Content-Length": "100" } }),
      MAX_BYTES,
    )
  );
});
