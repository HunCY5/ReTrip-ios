// 디스코드 웹훅 메시지 전송
// - 웹훅 주소를 아는 사람은 누구나 채널에 글을 쓸 수 있으므로 오류에도 주소를 담지 않음

const REQUEST_TIMEOUT_MS = 5_000;

export async function sendDiscordMessage(
  webhookUrl: string,
  content: string,
): Promise<void> {
  let response: Response;
  try {
    response = await fetch(webhookUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      // 메시지 내용으로 채널 멤버가 호출되지 않도록 멘션 비활성
      body: JSON.stringify({ content, allowed_mentions: { parse: [] } }),
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    });
  } catch (error) {
    // 원래 오류 메시지에는 요청 주소가 포함될 수 있어 오류 종류만 전달
    const reason = error instanceof Error ? error.name : "unknown";
    throw new Error(`Discord request failed: ${reason}`);
  }
  await response.body?.cancel();
  if (!response.ok) {
    throw new Error(`Discord request failed: ${response.status}`);
  }
}
