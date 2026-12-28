// AI 음악 신고 요청 본문 검증
// - 앨범 id와 신고 사유를 받음 (사유는 DB music_report_reason과 같은 값)

const REPORT_REASONS = ["INAPPROPRIATE_LYRICS", "COPYRIGHT", "ETC"] as const;

export type ReportReason = typeof REPORT_REASONS[number];

export interface ReportMusicRequest {
  albumId: number;
  reason: ReportReason;
}

// 올바른 요청이면 값 반환, 아니면 null
export function parseReportMusicRequest(
  body: unknown,
): ReportMusicRequest | null {
  const { albumId, reason } = (body ?? {}) as Record<string, unknown>;
  if (
    typeof albumId !== "number" || !Number.isInteger(albumId) || albumId <= 0
  ) {
    return null;
  }
  if (!isReportReason(reason)) {
    return null;
  }
  return { albumId, reason };
}

function isReportReason(value: unknown): value is ReportReason {
  return REPORT_REASONS.some((reason) => reason === value);
}
