// 외부 파일 다운로드
// - https 주소만 허용 (리다이렉트 중간 주소 포함)
// - 제한 시간과 크기 상한을 넘으면 중단

const HTTPS_PROTOCOL = "https:";
const MAX_REDIRECTS = 3;
const REDIRECT_STATUSES = new Set([301, 302, 303, 307, 308]);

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
  const response = await fetchFollowingHttpsRedirects(
    url,
    AbortSignal.timeout(limits.timeoutMs),
  );
  if (!response.ok) {
    await response.body?.cancel();
    throw new Error(`Download failed: ${response.status}`);
  }
  return await readBodyWithLimit(response, limits.maxBytes);
}

// 리다이렉트를 직접 따라가며 매 단계 주소가 https인지 확인 (제한 시간은 전체 과정에 적용)
async function fetchFollowingHttpsRedirects(
  url: string,
  signal: AbortSignal,
): Promise<Response> {
  let currentUrl = url;
  for (let redirectCount = 0;; redirectCount++) {
    if (!isHttpsUrl(currentUrl)) {
      throw new Error("Download URL must be https");
    }
    const response = await fetch(currentUrl, { redirect: "manual", signal });
    if (!REDIRECT_STATUSES.has(response.status)) {
      return response;
    }

    await response.body?.cancel();
    const location = response.headers.get("Location");
    if (!location) {
      throw new Error("Download redirect has no location");
    }
    if (redirectCount >= MAX_REDIRECTS) {
      throw new Error("Download redirected too many times");
    }
    currentUrl = new URL(location, currentUrl).toString();
  }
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
