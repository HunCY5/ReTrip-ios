// 외부 파일 다운로드 제한 (https 주소, 리다이렉트, 크기 상한)

import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { stub } from "jsr:@std/testing@1/mock";
import {
  downloadFile,
  isHttpsUrl,
  readBodyWithLimit,
} from "../_shared/download.ts";

const MAX_BYTES = 4;
const LIMITS = { timeoutMs: 1_000, maxBytes: MAX_BYTES };
const START_URL = "https://cdn.example.com/start.mp3";
const FILE_BYTES = [1, 2, 3];

function redirectTo(location: string): Response {
  return new Response(null, { status: 302, headers: { Location: location } });
}

// 주소별 응답을 돌려주는 가짜 fetch와 실제로 요청한 주소 목록
function stubFetch(responses: Record<string, () => Response>) {
  const requestedUrls: string[] = [];
  const fetchStub = stub(globalThis, "fetch", (input) => {
    const url = String(input);
    requestedUrls.push(url);
    const respond = responses[url];
    if (!respond) {
      return Promise.reject(new Error(`Unexpected request: ${url}`));
    }
    return Promise.resolve(respond());
  });
  return { fetchStub, requestedUrls };
}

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

Deno.test("https 리다이렉트는 따라가서 최종 파일 반환", async () => {
  const { fetchStub, requestedUrls } = stubFetch({
    [START_URL]: () => redirectTo("/next.mp3"),
    "https://cdn.example.com/next.mp3": () =>
      new Response(new Uint8Array(FILE_BYTES)),
  });
  try {
    const bytes = await downloadFile(START_URL, LIMITS);

    assertEquals(bytes, new Uint8Array(FILE_BYTES));
    assertEquals(requestedUrls, [
      START_URL,
      "https://cdn.example.com/next.mp3",
    ]);
  } finally {
    fetchStub.restore();
  }
});

Deno.test("리다이렉트 중간에 http 주소가 있으면 요청 전에 중단", async () => {
  const { fetchStub, requestedUrls } = stubFetch({
    [START_URL]: () => redirectTo("http://cdn.example.com/plain.mp3"),
    "http://cdn.example.com/plain.mp3": () =>
      redirectTo("https://cdn.example.com/final.mp3"),
  });
  try {
    await assertRejects(() => downloadFile(START_URL, LIMITS));
    assertEquals(requestedUrls, [START_URL]);
  } finally {
    fetchStub.restore();
  }
});

Deno.test("리다이렉트가 3회를 넘으면 중단", async () => {
  const { fetchStub, requestedUrls } = stubFetch({
    [START_URL]: () => redirectTo("https://cdn.example.com/1.mp3"),
    "https://cdn.example.com/1.mp3": () =>
      redirectTo("https://cdn.example.com/2.mp3"),
    "https://cdn.example.com/2.mp3": () =>
      redirectTo("https://cdn.example.com/3.mp3"),
    "https://cdn.example.com/3.mp3": () =>
      redirectTo("https://cdn.example.com/4.mp3"),
    "https://cdn.example.com/4.mp3": () =>
      new Response(new Uint8Array(FILE_BYTES)),
  });
  try {
    await assertRejects(() => downloadFile(START_URL, LIMITS));
    assertEquals(requestedUrls.length, 4);
  } finally {
    fetchStub.restore();
  }
});
