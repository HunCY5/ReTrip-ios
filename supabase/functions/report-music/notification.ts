// 새 신고를 운영자에게 디스코드로 알림
// - 신고 번호·사유·시각만 보내고, 가사와 회원 정보는 대시보드에서만 확인

import { discordTimestamp, notifyOperator } from "../_shared/discord.ts";
import type { ReportReason } from "./request.ts";

const REASON_LABELS: Record<ReportReason, string> = {
  INAPPROPRIATE_LYRICS: "부적절하거나 불쾌한 가사",
  COPYRIGHT: "저작권 침해 의심",
  ETC: "기타",
};

export interface MusicReport {
  id: number;
  reason: ReportReason;
  reportedAt: Date;
}

export function buildReportMessage(report: MusicReport): string {
  return [
    "**새 AI 음악 신고**",
    `신고 번호: ${report.id}`,
    `사유: ${REASON_LABELS[report.reason]}`,
    `시각: ${discordTimestamp(report.reportedAt)}`,
  ].join("\n");
}

export async function notifyReport(
  webhookUrl: string | undefined,
  report: MusicReport,
): Promise<void> {
  await notifyOperator(
    webhookUrl,
    buildReportMessage(report),
    `[report-music] reportId=${report.id}`,
  );
}
