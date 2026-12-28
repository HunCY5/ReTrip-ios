// 디스코드 웹훅으로 운영자에게 알림 전송
// - 웹훅 주소를 아는 사람은 누구나 채널에 글을 쓸 수 있으므로 오류에도 주소를 담지 않음

const REQUEST_TIMEOUT_MS = 5_000;
const MILLISECONDS_PER_SECOND = 1_000;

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

// 운영자 알림: 실패해도 예외 없이 로그만 남김 (알릴 내용은 이미 저장된 뒤라 요청 처리에는 영향 없음)
// - context: 로그에서 알림 대상을 찾기 위한 정보 (개인정보 제외)
export async function notifyOperator(
  webhookUrl: string | undefined,
  content: string,
  context: string,
): Promise<void> {
  if (!webhookUrl) {
    console.warn(`${context} webhook not configured`);
    return;
  }
  try {
    await sendDiscordMessage(webhookUrl, content);
  } catch (error) {
    console.error(`${context} notification failed`, error);
  }
}

// 디스코드가 보는 사람의 시간대로 바꿔 표시하는 시각 형식
export function discordTimestamp(date: Date): string {
  return `<t:${Math.floor(date.getTime() / MILLISECONDS_PER_SECOND)}:f>`;
}
