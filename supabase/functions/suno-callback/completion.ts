// 완료 반영 대상 조건
// - 아직 완료되지 않은 음악, 또는 이 콜백이 저장한 파일로 이미 완료된 음악
// - 앞선 반영 요청이 실제로는 저장됐는데 응답만 잃은 경우에도 다시 시도하면 같은 행이 반영 대상으로 잡힘

export const COMPLETED_STATUS = "COMPLETED";

export function completableMusicFilter(uploadedPath: string): string {
  return `status.neq.${COMPLETED_STATUS},music_path.eq."${uploadedPath}"`;
}
