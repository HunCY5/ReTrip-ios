// 문의 요청 본문 검증
// - 유형은 DB inquiry_category, 길이는 DB 제약과 같은 기준 사용
// - 이메일과 내용은 앞뒤 공백을 제거해 저장

const INQUIRY_CATEGORIES = ["BUG", "SUGGESTION", "ETC"] as const;

const MAX_CONTENT_LENGTH = 1_000;
const MAX_EMAIL_LENGTH = 254;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
// 앱 버전·OS 버전·기기 모델 (예: 1.0.10, 26.5, iPhone18,1)
const DEVICE_INFO_PATTERN = /^[0-9A-Za-z.,_-]{1,50}$/;

export type InquiryCategory = typeof INQUIRY_CATEGORIES[number];

export interface InquiryRequest {
  category: InquiryCategory;
  replyEmail: string;
  content: string;
  appVersion: string;
  osVersion: string;
  deviceModel: string;
}

// 올바른 요청이면 값 반환, 아니면 null
export function parseInquiryRequest(body: unknown): InquiryRequest | null {
  const fields = (body ?? {}) as Record<string, unknown>;
  const { category, appVersion, osVersion, deviceModel } = fields;
  const replyEmail = trimmedText(fields.replyEmail, MAX_EMAIL_LENGTH);
  const content = trimmedText(fields.content, MAX_CONTENT_LENGTH);

  if (!isInquiryCategory(category)) {
    return null;
  }
  if (!replyEmail || !EMAIL_PATTERN.test(replyEmail) || !content) {
    return null;
  }
  if (
    !isDeviceInfo(appVersion) || !isDeviceInfo(osVersion) ||
    !isDeviceInfo(deviceModel)
  ) {
    return null;
  }
  return { category, replyEmail, content, appVersion, osVersion, deviceModel };
}

// MARK: - Private

function isInquiryCategory(value: unknown): value is InquiryCategory {
  return INQUIRY_CATEGORIES.some((category) => category === value);
}

function isDeviceInfo(value: unknown): value is string {
  return typeof value === "string" && DEVICE_INFO_PATTERN.test(value);
}

// 앞뒤 공백을 제거한 글, 비어 있거나 최대 길이를 넘으면 null
// - DB char_length와 같도록 UTF-16 단위가 아닌 문자 코드 수로 계산
function trimmedText(value: unknown, maxLength: number): string | null {
  if (typeof value !== "string") {
    return null;
  }
  const trimmed = value.trim();
  if (!trimmed || [...trimmed].length > maxLength) {
    return null;
  }
  return trimmed;
}
