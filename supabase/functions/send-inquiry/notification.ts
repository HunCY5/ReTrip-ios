// 새 문의를 운영자에게 디스코드로 알림
// - 문의 번호·유형·앱 버전·시각만 보내고, 이메일과 문의 내용은 대시보드에서만 확인

import { discordTimestamp, notifyOperator } from "../_shared/discord.ts";
import type { InquiryCategory } from "./request.ts";

const CATEGORY_LABELS: Record<InquiryCategory, string> = {
  BUG: "오류 신고",
  SUGGESTION: "기능 제안",
  ETC: "기타",
};

export interface Inquiry {
  id: number;
  category: InquiryCategory;
  appVersion: string;
  receivedAt: Date;
}

export function buildInquiryMessage(inquiry: Inquiry): string {
  return [
    "**새 문의**",
    `문의 번호: ${inquiry.id}`,
    `유형: ${CATEGORY_LABELS[inquiry.category]}`,
    `앱 버전: ${inquiry.appVersion}`,
    `시각: ${discordTimestamp(inquiry.receivedAt)}`,
  ].join("\n");
}

export async function notifyInquiry(
  webhookUrl: string | undefined,
  inquiry: Inquiry,
): Promise<void> {
  await notifyOperator(
    webhookUrl,
    buildInquiryMessage(inquiry),
    `[send-inquiry] inquiryId=${inquiry.id}`,
  );
}
