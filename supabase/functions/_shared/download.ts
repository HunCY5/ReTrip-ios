// 외부 파일 다운로드
// - https 주소만 허용 (리다이렉트된 최종 주소 포함)
// - 제한 시간과 크기 상한을 넘으면 중단

const HTTPS_PROTOCOL = "https:";

export interface DownloadLimits {
  timeoutMs: number;
  maxBytes: number;
}

export function isHttpsUrl(value: string): boolean {
  try {
    return new URL(value).protocol === HTTPS_PROTOCOL;
  } catch {
    return false;
  }
}

export async function downloadFile(
  url: string,
  limits: DownloadLimits,
): Promise<Uint8Array> {
  if (!isHttpsUrl(url)) {
    throw new Error("Download URL must be https");
  }
  const response = await fetch(url, {
    signal: AbortSignal.timeout(limits.timeoutMs),
  });
  if (!isHttpsUrl(response.url)) {
    await response.body?.cancel();
    throw new Error("Download redirected to a non-https URL");
  }
  if (!response.ok) {
    await response.body?.cancel();
    throw new Error(`Download failed: ${response.status}`);
  }
  return await readBodyWithLimit(response, limits.maxBytes);
}

// 응답 본문을 크기 상한까지만 읽음 (상한을 넘으면 읽기를 멈추고 throw)
export async function readBodyWithLimit(
  response: Response,
  maxBytes: number,
): Promise<Uint8Array> {
  const declaredLength = Number(response.headers.get("Content-Length"));
  if (declaredLength > maxBytes) {
    await response.body?.cancel();
    throw new Error(`File too large: ${declaredLength} bytes`);
  }
  if (!response.body) {
    return new Uint8Array();
  }

  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let totalLength = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) {
      break;
    }
    totalLength += value.length;
    if (totalLength > maxBytes) {
      await reader.cancel();
      throw new Error(`File too large: over ${maxBytes} bytes`);
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(totalLength);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.length;
  }
  return bytes;
}
