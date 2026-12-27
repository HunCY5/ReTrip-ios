// 새 신고를 운영자에게 디스코드로 알림
// - 신고 번호·사유·시각만 보내고, 가사와 회원 정보는 대시보드에서만 확인
// - 알림에 실패해도 신고는 이미 저장됐으므로 로그만 남김

import { sendDiscordMessage } from "../_shared/discord.ts";
import type { ReportReason } from "./request.ts";

const MILLISECONDS_PER_SECOND = 1_000;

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
  const seconds = Math.floor(
    report.reportedAt.getTime() / MILLISECONDS_PER_SECOND,
  );
  return [
    "**새 AI 음악 신고**",
    `신고 번호: ${report.id}`,
    `사유: ${REASON_LABELS[report.reason]}`,
    // 디스코드가 보는 사람의 시간대로 바꿔 표시하는 형식
    `시각: <t:${seconds}:f>`,
  ].join("\n");
}

export async function notifyReport(
  webhookUrl: string | undefined,
  report: MusicReport,
): Promise<void> {
  if (!webhookUrl) {
    console.warn(
      `[report-music] webhook not configured, reportId=${report.id}`,
    );
    return;
  }
  try {
    await sendDiscordMessage(webhookUrl, buildReportMessage(report));
  } catch (error) {
    console.error(
      `[report-music] notification failed reportId=${report.id}`,
      error,
    );
  }
}
